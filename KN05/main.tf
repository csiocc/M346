# KN05: Speicher als Code
# Eine Instanz mit drei Speicherarten: Root-Disk (Teil A), separates EBS-Volume (B1), S3-Bucket (B2).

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

# ---------- A: Security Group und Instanz ----------

resource "aws_security_group" "speicher" {
  name        = "KN05-SG-Christian"
  description = "KN05: SSH eingehend, ausgehend alles" # nur ASCII erlaubt
  # keine vpc_id: die Gruppe entsteht in der Standard-VPC

  ingress { # eingehende Regel
    description = "SSH"
    from_port   = 22 # from_port bis to_port ist ein Bereich, hier nur Port 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # Quelle: jede IPv4-Adresse
  }

  # Ausgehend alles erlauben. Im GUI ist diese Regel automatisch dabei, OpenTofu entfernt sie,
  # wenn sie nicht im Code steht. Ohne sie könnte die Instanz keine Pakete herunterladen
  # und S3 nicht erreichen (aws s3 cp geht über HTTPS nach aussen).
  egress {
    from_port   = 0 # Port 0 bis 0 zusammen mit Protokoll -1 bedeutet: alle Ports
    to_port     = 0
    protocol    = "-1" # -1 = alle Protokolle
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "KN05-SG-Christian"
  }
}

resource "aws_instance" "speicher" {
  ami           = "ami-02fffd5f990bcc920" # Ubuntu Server 26.04 LTS (amd64) in us-east-1, AMI-IDs gelten pro Region
  instance_type = "t3.micro"              # 2 vCPU, 1 GiB RAM

  # B1: Zone fest vorgeben. Ein EBS-Volume kann nur an eine Instanz in derselben Zone hängen,
  # und die Zone eines Volumes lässt sich nicht ändern. Ohne diese Zeile könnte AWS die Instanz
  # bei einem Replace in eine andere Zone legen, dann müsste OpenTofu das Daten-Volume neu
  # (und leer) erstellen. Ohne subnet_id landet die Instanz im Standard-Subnetz dieser Zone.
  availability_zone = "us-east-1a"

  vpc_security_group_ids = [aws_security_group.speicher.id]

  # B2: Die Instanz bekommt die Rolle aus dem vorgefertigten Instance Profile des Learner Labs.
  # Darüber holt sich die AWS CLI auf der Instanz kurzlebige Zugangsdaten, ich muss keine hinkopieren.
  # Ohne diese Zeile meldet aws s3 cp, dass keine Credentials gefunden wurden.
  iam_instance_profile = "LabInstanceProfile"

  # Mein Template plus awscli. Kein key_name nötig, die SSH-Schlüssel stehen im cloud-init.
  user_data = file("cloud-init.yaml")

  # cloud-init läuft nur beim ersten Boot. Ändert sich die Datei, soll die Instanz ersetzt werden,
  # sonst würde das geänderte cloud-init nie ausgeführt (Beobachtung aus KN03).
  user_data_replace_on_change = true

  # Kein root_block_device-Block: Die Root-Disk entsteht aus dem AMI (8 GB, gp3) und bekommt
  # den Standardwert delete_on_termination = true. Sie wird also mit der Instanz gelöscht (Teil A).

  tags = {
    Name = "KN05-Speicher" # Name im GUI. Für -replace zählt die Adresse aws_instance.speicher, nicht dieser Tag.
  }
}

# ---------- B1: Blockspeicher, separates EBS-Volume ----------

# Eigene Ressource mit eigener Adresse im State. Ein Replace der Instanz fasst sie nicht an,
# darum bleiben die Daten darauf erhalten.
resource "aws_ebs_volume" "daten" {
  availability_zone = aws_instance.speicher.availability_zone # muss zur Instanz passen, darum Referenz statt fester Wert
  size              = 5                                       # Grösse in GiB
  type              = "gp3"                                   # Standard-SSD

  tags = { Name = "KN05-Daten" }
}

# Die Verbindung zwischen Volume und Instanz ist eine eigene Ressource. Beim Replace der Instanz
# ändert sich instance_id, darum wird nur diese Verbindung neu erstellt, das Volume bleibt.
resource "aws_volume_attachment" "daten" {
  device_name = "/dev/sdf" # Name aus Sicht von AWS. Auf t3 (Nitro) heisst die Disk im Betriebssystem /dev/nvme1n1.
  volume_id   = aws_ebs_volume.daten.id
  instance_id = aws_instance.speicher.id
}

# ---------- B2: Objektspeicher, S3-Bucket ----------

# Den Bucket habe ich von Hand in der AWS-Konsole erstellt, weil resource "aws_s3_bucket" im
# Learner Lab an einem gesperrten API-Aufruf scheitert. Die Datenquelle liest ihn nur aus und
# erstellt, ändert und löscht nichts. tofu destroy lässt den Bucket deshalb stehen.
data "aws_s3_bucket" "backup" {
  bucket = "kn05-christian-57630" # muss exakt dem Namen des von Hand erstellten Buckets entsprechen
}

# ---------- Outputs ----------

output "public_ip" { # ändert sich bei jedem Replace, darum als Output
  value = aws_instance.speicher.public_ip
}

output "instance_id" { # daran sieht man, dass nach dem Replace eine andere Instanz läuft
  value = aws_instance.speicher.id
}

output "volume_id" { # bleibt über jeden Replace gleich
  value = aws_ebs_volume.daten.id
}

output "bucket" { # Name für aws s3 cp auf der Instanz
  value = data.aws_s3_bucket.backup.bucket
}
