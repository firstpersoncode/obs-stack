terraform {
  required_providers {
    aws = { source = "hashicorp/aws", version = ">= 5.0" }
  }
}

# contract vars
variable "name" { type = string }
variable "role" { type = string }
variable "region" { type = string }
variable "instance_type" { type = string }
variable "image" { type = string }
variable "ssh_public_key" { type = string }
variable "ssh_allowed_cidr" { type = string }
variable "vpc_cidr" { type = string }
variable "user_data" {
  type      = string
  sensitive = true
}
variable "tags" {
  type    = map(string)
  default = {}
}

# aws-specific
variable "vpc_id" { type = string }
variable "subnet_id" { type = string }
variable "instance_profile_name" {
  type    = string
  default = ""
}

data "aws_ami" "ubuntu" {
  count       = var.image == "" ? 1 : 0
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

locals {
  ami_id = var.image != "" ? var.image : data.aws_ami.ubuntu[0].id
  tags   = merge(var.tags, { Name = var.name, Role = var.role })
}

resource "aws_key_pair" "this" {
  key_name   = "${var.name}-deploy"
  public_key = var.ssh_public_key
  tags       = local.tags
}

resource "aws_security_group" "this" {
  name        = "${var.name}-sg"
  description = "obs-stack ${var.role}"
  vpc_id      = var.vpc_id
  tags        = local.tags

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.ssh_allowed_cidr]
  }

  dynamic "ingress" {
    for_each = var.role == "manager" ? [80, 443] : []
    content {
      description = "public"
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }

  ingress {
    description = "swarm-mgr"
    from_port   = 2377
    to_port     = 2377
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }
  ingress {
    description = "swarm-node-tcp"
    from_port   = 7946
    to_port     = 7946
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }
  ingress {
    description = "swarm-node-udp"
    from_port   = 7946
    to_port     = 7946
    protocol    = "udp"
    cidr_blocks = [var.vpc_cidr]
  }
  ingress {
    description = "swarm-overlay"
    from_port   = 4789
    to_port     = 4789
    protocol    = "udp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "this" {
  ami                         = local.ami_id
  instance_type               = var.instance_type
  subnet_id                   = var.subnet_id
  vpc_security_group_ids      = [aws_security_group.this.id]
  key_name                    = aws_key_pair.this.key_name
  iam_instance_profile        = var.instance_profile_name != "" ? var.instance_profile_name : null
  associate_public_ip_address = true
  user_data                   = var.user_data

  root_block_device {
    volume_size = 40
    volume_type = "gp3"
    encrypted   = true
  }
  metadata_options {
    http_tokens = "required"
  }
  tags = local.tags

  lifecycle {
    ignore_changes = [user_data, ami]
  }
}

output "instance_id" { value = aws_instance.this.id }
output "public_ip" { value = aws_instance.this.public_ip }
output "private_ip" { value = aws_instance.this.private_ip }
output "hostname" { value = var.name }
output "role" { value = var.role }
