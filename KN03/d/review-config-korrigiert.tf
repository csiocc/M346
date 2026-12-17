# KN03 D: korrigierte Fassung von review-config.tf (Datenbank-Server)
# Die Begründungen zu jeder Korrektur stehen in der readme.md, Abschnitt D.

terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

provider "aws" {
  region = "us-east-1" # Learner Lab läuft nur in us-east-1 (vorher eu-central-1)
  # access_key und secret_key entfernt: Zugangsdaten kommen aus ~/.aws/credentials
}

variable "admin_cidr" { # von wo SSH erlaubt ist, z. B. "203.0.113.7/32" für eine einzelne IP
  type        = string
  description = "IP-Bereich, aus dem SSH auf den DB-Server erlaubt ist"
  # bewusst kein default: wer die Konfiguration anwendet, muss die Quelle selbst angeben
}

# Security Group des Webservers. Sie ist hier nur da, damit die DB-Regel eine Quelle hat,
# auf die sie verweisen kann.
resource "aws_security_group" "web_sg" {
  name        = "web-security-group"
  description = "Security group for the web server"

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # eine Webseite darf öffentlich sein
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "db_sg" {
  name        = "database-security-group"
  description = "Security group for the database server"

  ingress {
    description     = "MySQL/MariaDB nur vom Webserver"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.web_sg.id] # Quelle ist die Security Group des Webservers, nicht mehr 0.0.0.0/0
  }

  ingress {
    description = "SSH nur von der Admin-IP"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.admin_cidr] # vorher 0.0.0.0/0 offen für alle
  }

  egress { # ausgehend alles, für Updates und Paketinstallation
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "database-sg"
  }
}

resource "aws_instance" "database" {
  ami                    = "ami-02fffd5f990bcc920" # Ubuntu Server 26.04 LTS in us-east-1 (vorher eine veraltete AMI-ID aus einer anderen Region)
  instance_type          = "t3.micro"              # aktuelle Generation (vorher t2.micro)
  vpc_security_group_ids = [aws_security_group.db_sg.id]

  # Benutzer und SSH-Schlüssel kommen aus cloud-init. Im Original gab es weder key_name
  # noch user_data, es hätte sich also niemand anmelden können.
  user_data                   = file("../b/cloud-init-template.yaml")
  user_data_replace_on_change = true

  tags = {
    Name = "database-server"
  }
}
