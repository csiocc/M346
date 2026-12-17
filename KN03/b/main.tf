# KN03 B: Instanz, Security Group und cloud-init als Code (Umgebung aus KN02 Teil C)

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

resource "aws_security_group" "kn03" {
  name        = "KN03-SG-Christian-B"
  description = "KN03: SSH und HTTP eingehend, ausgehend alles" # nur ASCII erlaubt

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
    Name = "KN03-SG-Christian-B" # Tag "Name", steht im GUI in der Spalte Name
  }
}

resource "aws_instance" "kn03" {
  ami           = "ami-02fffd5f990bcc920" # Ubuntu Server 26.04 LTS (amd64) in us-east-1, AMI-IDs gelten pro Region
  instance_type = "t3.micro"              # 2 vCPU, 1 GiB RAM

  # Referenz auf die Security Group oben. Die ID gibt es erst, wenn AWS die Gruppe erstellt hat,
  # darum erstellt OpenTofu zuerst die Security Group und dann die Instanz.
  vpc_security_group_ids = [aws_security_group.kn03.id]

  # Inhalt der cloud-init-Datei als User data mitgeben. Kein key_name nötig,
  # die SSH-Schlüssel für den Benutzer csi stehen im cloud-init.
  user_data = file("cloud-init-template.yaml")

  # cloud-init läuft nur beim ersten Boot. Ändert sich die Datei, soll die Instanz deshalb
  # ersetzt werden. Ohne diese Zeile würde der AWS-Provider die Instanz nur stoppen und
  # mit neuem User data wieder starten, das geänderte cloud-init würde aber nie ausgeführt.
  user_data_replace_on_change = true

  tags = {
    Name = "KN03-Christian-Web" # Name der Instanz im GUI
  }
}

output "public_ip" { # wird nach tofu apply angezeigt, später abrufbar mit tofu output
  value = aws_instance.kn03.public_ip
}
