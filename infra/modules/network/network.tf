# network/network.tf - réseau FlashTicket à trois segments (public, applicatif, données).
# Non exécuté ici : valider avec `terraform init -backend=false && terraform validate && terraform plan`.
terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 5.40" }
  }
}

variable "region" { default = "eu-west-3" }
variable "zones" { default = ["eu-west-3a", "eu-west-3b"] }
variable "app_port" { default = 8443 }
variable "data_port" { default = 5432 } # port du magasin de données (à adapter)

provider "aws" {
  region = var.region
}

resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  tags                 = { Name = "flashticket" }
}

# 3 segments x 2 zones : 10.0.1.x/10.0.2.x public, 10.0.11.x/10.0.12.x applicatif, 10.0.21.x/10.0.22.x données
resource "aws_subnet" "public" {
  count             = 2
  vpc_id            = aws_vpc.main.id
  availability_zone = var.zones[count.index]
  cidr_block        = "10.0.${count.index + 1}.0/24"
  tags              = { Name = "public-${count.index}", segment = "public" }
}

resource "aws_subnet" "app" {
  count             = 2
  vpc_id            = aws_vpc.main.id
  availability_zone = var.zones[count.index]
  cidr_block        = "10.0.${count.index + 11}.0/24"
  tags              = { Name = "app-${count.index}", segment = "app" }
}

resource "aws_subnet" "data" {
  count             = 2
  vpc_id            = aws_vpc.main.id
  availability_zone = var.zones[count.index]
  cidr_block        = "10.0.${count.index + 21}.0/24"
  tags              = { Name = "data-${count.index}", segment = "data" }
}

resource "aws_security_group" "public" {
  name_prefix = "ft-public-"
  vpc_id      = aws_vpc.main.id
  description = "Entree Internet en HTTPS uniquement"
}

resource "aws_security_group" "app" {
  name_prefix = "ft-app-"
  vpc_id      = aws_vpc.main.id
  description = "Applicatif : accepte uniquement le segment public"
}

resource "aws_security_group" "data" {
  name_prefix = "ft-data-"
  vpc_id      = aws_vpc.main.id
  description = "Donnees : accepte uniquement l'applicatif"
}

resource "aws_vpc_security_group_ingress_rule" "public_https" {
  security_group_id = aws_security_group.public.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_ingress_rule" "app_from_public" {
  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.public.id
  ip_protocol                  = "tcp"
  from_port                    = var.app_port
  to_port                      = var.app_port
}

resource "aws_vpc_security_group_ingress_rule" "data_from_app" {
  security_group_id            = aws_security_group.data.id
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = var.data_port
  to_port                      = var.data_port
}
