data "aws_ami" "ubuntu" {
  count       = var.ami_id == "" ? 1 : 0
  most_recent = true
  owners      = ["099720109477"] # Canonical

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
  hostname = var.name
  ami_id   = var.ami_id != "" ? var.ami_id : data.aws_ami.ubuntu[0].id
  tags     = merge(var.tags, { Name = var.name, Role = var.role, ManagedBy = "terraform", Stack = "obs-stack" })
}

resource "aws_key_pair" "this" {
  key_name   = "${var.name}-deploy"
  public_key = var.ssh_public_key
  tags       = local.tags
}

resource "aws_security_group" "this" {
  name        = "${var.name}-sg"
  description = "obs-stack ${var.role} node"
  vpc_id      = var.vpc_id
  tags        = local.tags

  ingress {
    description = "SSH from admin CIDR"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.ssh_allowed_cidr]
  }

  dynamic "ingress" {
    for_each = var.role == "manager" ? [80, 443] : []
    content {
      description = "Public HTTP/HTTPS"
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }

  ingress {
    description = "Swarm manager"
    from_port   = 2377
    to_port     = 2377
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }
  ingress {
    description = "Swarm node TCP"
    from_port   = 7946
    to_port     = 7946
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }
  ingress {
    description = "Swarm node UDP"
    from_port   = 7946
    to_port     = 7946
    protocol    = "udp"
    cidr_blocks = [var.vpc_cidr]
  }
  ingress {
    description = "Swarm overlay VXLAN"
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

module "cloudinit" {
  source         = "../../modules/cloudinit"
  role           = var.role
  hostname       = local.hostname
  ssh_public_key = var.ssh_public_key
  admin_cidr     = var.ssh_allowed_cidr
  vpc_cidr       = var.vpc_cidr
  private_ip     = "" # auto-detect at boot
  manager_ip     = var.swarm_manager_ip
  secret_manager = var.secret_manager
}

resource "aws_instance" "this" {
  ami                         = local.ami_id
  instance_type               = var.instance_type
  subnet_id                   = var.subnet_id
  vpc_security_group_ids      = [aws_security_group.this.id]
  key_name                    = aws_key_pair.this.key_name
  iam_instance_profile        = var.instance_profile_name != "" ? var.instance_profile_name : null
  associate_public_ip_address = var.associate_public_ip
  user_data                   = module.cloudinit.user_data

  root_block_device {
    volume_size = 40
    volume_type = "gp3"
    encrypted   = true
  }

  metadata_options {
    http_tokens = "required" # IMDSv2
  }

  tags = local.tags

  lifecycle {
    ignore_changes = [user_data, ami]
  }
}

# Optional Route53 DNS (when domain+dns_zone provided). dns_zone is zone id.
resource "aws_route53_record" "a" {
  count   = (var.domain != "" && var.dns_zone != "") ? 1 : 0
  zone_id = var.dns_zone
  name    = var.domain
  type    = "A"
  ttl     = 300
  records = [aws_instance.this.public_ip]
}
