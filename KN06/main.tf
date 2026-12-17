# KN06: Infrastruktur für den Web+DB-Stack, Gruppe A
# Das ist mein Projekt aus KN04 (Subnetz 172.31.101.0/24, Webserver 172.31.101.10, Intern 172.31.101.20).
# Neu in KN06: Apache ist aus dem cloud-init der Web-Instanz entfernt (installiert jetzt Ansible),
# die Intern-Instanz ist der Datenbankserver, ihre öffentliche IP ist ein Output (fürs Inventar).

terraform {
  required_providers { # welche Provider dieses Projekt braucht, tofu init lädt sie herunter
    aws = {
      source = "hashicorp/aws" # Adresse des AWS-Providers in der Registry
    }
  }
}

provider "aws" {
  region = "us-east-1" # das Learner Lab läuft nur in us-east-1
  # keine Zugangsdaten hier: der Provider liest sie aus ~/.aws/credentials
}

# ---------- B1: Datenquelle und Subnetz ----------

# Datenquelle: liest die bestehende Standard-VPC nur aus, erstellt und ändert nichts.
# Die VPC-ID ist in jedem Account anders, darum wird sie nachgeschlagen und nicht hineinkopiert.
data "aws_vpc" "default" {
  default = true # Suchfilter: die VPC, die AWS als Standard-VPC markiert hat
}

resource "aws_subnet" "kn04" {
  vpc_id     = data.aws_vpc.default.id # das Subnetz entsteht in der Standard-VPC (172.31.0.0/16)
  cidr_block = "172.31.101.0/24"       # Gruppe A: 172.31.101.0 bis 172.31.101.255

  # Ohne diese Zeile wählt AWS die Zone selbst. In us-east-1e gibt es keine t3-Instanzen,
  # dort würde die Instanz nicht starten. Darum lege ich die Zone fest.
  availability_zone = "us-east-1a"

  # Instanzen in diesem Subnetz bekommen beim Start automatisch eine öffentliche IP.
  # Ohne diese Zeile hätten sie nur die private IP und wären per SSH nicht erreichbar.
  map_public_ip_on_launch = true

  tags = {
    Name = "Sub-KN04-A"
  }
}

# ---------- B2: Security Groups ----------

resource "aws_security_group" "web" {
  name        = "SG-Web-A"
  description = "KN04 Webserver: SSH und HTTP aus dem Internet" # nur ASCII erlaubt
  vpc_id      = data.aws_vpc.default.id                         # Security Groups gehören zu einer VPC, nicht zu einem Subnetz

  ingress { # eingehende Regel
    description = "SSH"
    from_port   = 22 # from_port bis to_port ist ein Bereich, hier nur Port 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # Quelle: jede IPv4-Adresse
  }

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Ausgehend alles erlauben. Im GUI ist diese Regel automatisch dabei, OpenTofu entfernt sie,
  # wenn sie nicht im Code steht. Ohne sie könnte die Instanz keine Pakete herunterladen.
  egress {
    from_port   = 0 # Port 0 bis 0 zusammen mit Protokoll -1 bedeutet: alle Ports
    to_port     = 0
    protocol    = "-1" # -1 = alle Protokolle
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "SG-Web-A"
  }
}

resource "aws_security_group" "intern" {
  name        = "SG-Intern-A"
  description = "KN04 Intern: SSH aus dem Internet, MySQL nur von SG-Web"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # Administration, im Schulkontext vertretbar
  }

  ingress {
    description = "MySQL nur vom Webserver"
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    # Quelle ist kein IP-Bereich, sondern eine Security Group: Es dürfen nur Instanzen
    # verbinden, die selbst in SG-Web sind. Aus dem Internet und vom Rest des Subnetzes
    # bleibt 3306 zu. Die Datenbank ist nie öffentlich erreichbar.
    security_groups = [aws_security_group.web.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "SG-Intern-A"
  }
}

# ---------- B3: Instanzen mit festen privaten IPs ----------

resource "aws_instance" "web" {
  ami           = "ami-02fffd5f990bcc920" # Ubuntu Server 26.04 LTS (amd64) in us-east-1, AMI-IDs gelten pro Region
  instance_type = "t3.micro"              # 2 vCPU, 1 GiB RAM

  subnet_id  = aws_subnet.kn04.id # in mein Subnetz statt in ein zufälliges Standard-Subnetz
  private_ip = "172.31.101.10"    # feste private IP (Gruppe A), muss im CIDR des Subnetzes liegen

  vpc_security_group_ids = [aws_security_group.web.id]

  # Mein Template ohne Zusatzpakete. Apache installiert in KN06 Ansible, nicht mehr cloud-init.
  # Kein key_name nötig, die SSH-Schlüssel stehen im cloud-init.
  user_data = file("cloud-init-web.yaml")

  # cloud-init läuft nur beim ersten Boot. Ändert sich die Datei, soll die Instanz ersetzt werden,
  # sonst würde das geänderte cloud-init nie ausgeführt (Beobachtung aus KN03).
  user_data_replace_on_change = true

  tags = {
    Name = "KN06-Web-A" # Rolle: Webserver (Apache und PHP kommen per Ansible)
  }
}

resource "aws_instance" "intern" {
  ami           = "ami-02fffd5f990bcc920"
  instance_type = "t3.micro"

  subnet_id  = aws_subnet.kn04.id
  private_ip = "172.31.101.20" # zweite feste IP der Gruppe A

  vpc_security_group_ids = [aws_security_group.intern.id]

  user_data                   = file("cloud-init-intern.yaml") # mein Template ohne Zusatzpakete
  user_data_replace_on_change = true

  tags = {
    Name = "KN06-DB-A" # Rolle: Datenbankserver (MariaDB kommt per Ansible). Die Adresse bleibt aws_instance.intern.
  }
}

# ---------- KN06 E: Daten-Volume für die DB-Instanz ----------

# Eigene Ressource mit eigener Adresse im State (wie in KN05). Ein Replace der Instanz fasst sie
# nicht an, die Daten darauf bleiben erhalten.
resource "aws_ebs_volume" "daten" {
  # Ein Volume kann nur an eine Instanz in derselben Zone hängen. Die Zone ist am Subnetz
  # festgelegt (us-east-1a), die Instanz liegt im Subnetz, darum die Referenz auf das Subnetz.
  availability_zone = aws_subnet.kn04.availability_zone
  size              = 5     # Grösse in GiB
  type              = "gp3" # Standard-SSD

  tags = { Name = "KN06-Daten-A" }
}

# Verbindung zwischen Volume und DB-Instanz. Beim Replace der Instanz ändert sich instance_id,
# darum wird nur diese Verbindung neu erstellt, das Volume bleibt.
resource "aws_volume_attachment" "daten" {
  device_name = "/dev/sdf" # Name aus Sicht von AWS. Auf t3 (Nitro) heisst die Disk im Betriebssystem /dev/nvme1n1.
  volume_id   = aws_ebs_volume.daten.id
  instance_id = aws_instance.intern.id
}

# ---------- B4: Elastic IP und Outputs ----------

# Reserviert eine feste öffentliche IP und hängt sie an die Web-Instanz.
# Sie ersetzt dort die automatisch zugeteilte öffentliche IP und bleibt bei Stop/Start gleich.
resource "aws_eip" "web" {
  instance = aws_instance.web.id

  tags = {
    Name = "IP-Web-A"
  }
}

output "elastic_ip" { # unter dieser Adresse ist der Webserver aus dem Internet erreichbar
  value = aws_eip.web.public_ip
}

output "private_ip_web" {
  value = aws_instance.web.private_ip
}

output "private_ip_intern" { # kommt als db_host in group_vars/all.yaml
  value = aws_instance.intern.private_ip
}

output "public_ip_intern" { # ändert sich bei jedem Replace, kommt ins Inventar (Gruppe db)
  value = aws_instance.intern.public_ip
}

output "volume_id" { # bleibt über jeden Replace der DB-Instanz gleich
  value = aws_ebs_volume.daten.id
}
