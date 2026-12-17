# KN03 A2: eine einzelne Security Group, um den Zyklus init/plan/apply/destroy zu üben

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

# "aws_security_group" ist der Ressourcentyp, "kn03" der Name, unter dem ich sie im Code anspreche
resource "aws_security_group" "kn03" {
  name        = "KN03-SG-Christian"               # Name der Security Group in AWS
  description = "KN03 A2: SSH und HTTP eingehend" # Beschreibung der Gruppe, nur ASCII erlaubt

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

  # Kein egress-Block: die Gruppe hat damit keine ausgehende Regel. In A2 hängt keine Instanz
  # daran, in Teil B ist ausgehend alles erlaubt.

  tags = {
    Name = "KN03-SG-Christian" # Tag "Name", steht im GUI in der Spalte Name
  }
}
