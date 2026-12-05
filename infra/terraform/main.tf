# Unified obs-stack infrastructure root.
# ONE codebase, TWO variable files (environments/dev.tfvars, environments/prod.tfvars).
#
# Usage:
#   terraform -chdir=infra/terraform init
#   terraform -chdir=infra/terraform apply -var-file=environments/dev.tfvars
#   terraform -chdir=infra/terraform apply -var-file=environments/prod.tfvars
#
# The selected provider is controlled by cloud_provider in the tfvars.

locals {
  is_libvirt      = var.cloud_provider == "libvirt"
  is_hetzner      = var.cloud_provider == "hetzner"
  is_aws          = var.cloud_provider == "aws"
  is_azure        = var.cloud_provider == "azure"
  is_digitalocean = var.cloud_provider == "digitalocean"

  name_prefix = "${var.name_prefix}-${var.environment}"
  common_tags = merge(var.tags, {
    project     = "obs-stack"
    environment = var.environment
    managed_by  = "terraform"
  })

  managers = [for i in range(var.manager_count) : {
    name = "${local.name_prefix}-mgr-${i + 1}"
    role = "manager"
  }]
  workers = [for i in range(var.worker_count) : {
    name = "${local.name_prefix}-wkr-${i + 1}"
    role = "worker"
  }]
}

# --- cloud-init rendering (identical across providers) ---
module "manager_init" {
  source         = "./modules/swarm-manager"
  count          = var.manager_count
  hostname       = local.managers[count.index].name
  ssh_public_key = var.ssh_public_key
  admin_cidr     = var.ssh_allowed_cidr
  vpc_cidr       = var.vpc_cidr
  advertise_ip   = "" # auto-detect at boot
  secret_manager = var.secret_manager
  obs_repo_url   = var.obs_repo_url
  obs_repo_ref   = var.obs_repo_ref
  obs_stack_name = var.obs_stack_name
  stack_profile  = var.environment
}

# Workers need manager IP; resolved per-provider below via output.
# We render worker user_data after manager IP is known by using per-provider modules.

# --- libvirt (dev: local VMs) ---
module "libvirt_manager" {
  source           = "./providers/libvirt"
  count            = local.is_libvirt ? var.manager_count : 0
  name             = local.managers[count.index].name
  role             = "manager"
  region           = var.region
  instance_type    = var.manager_instance_type
  image            = var.libvirt_base_image
  ssh_public_key   = var.ssh_public_key
  ssh_allowed_cidr = var.ssh_allowed_cidr
  vpc_cidr         = var.vpc_cidr
  user_data        = module.manager_init[count.index].user_data
  tags             = local.common_tags

  libvirt_uri     = var.libvirt_uri
  libvirt_pool    = var.libvirt_pool
  libvirt_network = var.libvirt_network
  memory_mb       = var.libvirt_manager_memory_mb
  vcpus           = var.libvirt_manager_vcpus
}

module "libvirt_worker_init" {
  source         = "./modules/swarm-worker"
  count          = local.is_libvirt ? var.worker_count : 0
  hostname       = local.workers[count.index].name
  ssh_public_key = var.ssh_public_key
  admin_cidr     = var.ssh_allowed_cidr
  vpc_cidr       = var.vpc_cidr
  manager_ip     = local.is_libvirt && var.manager_count > 0 ? module.libvirt_manager[0].private_ip : ""
  secret_manager = var.secret_manager
}

module "libvirt_worker" {
  source           = "./providers/libvirt"
  count            = local.is_libvirt ? var.worker_count : 0
  name             = local.workers[count.index].name
  role             = "worker"
  region           = var.region
  instance_type    = var.worker_instance_type != "" ? var.worker_instance_type : var.manager_instance_type
  image            = var.libvirt_base_image
  ssh_public_key   = var.ssh_public_key
  ssh_allowed_cidr = var.ssh_allowed_cidr
  vpc_cidr         = var.vpc_cidr
  user_data        = module.libvirt_worker_init[count.index].user_data
  tags             = local.common_tags

  libvirt_uri     = var.libvirt_uri
  libvirt_pool    = var.libvirt_pool
  libvirt_network = var.libvirt_network
  memory_mb       = var.libvirt_worker_memory_mb
  vcpus           = var.libvirt_worker_vcpus

  depends_on = [module.libvirt_manager]
}

# --- hetzner (prod) ---
module "hetzner_manager" {
  source           = "./providers/hetzner"
  count            = local.is_hetzner ? var.manager_count : 0
  name             = local.managers[count.index].name
  role             = "manager"
  region           = var.region
  instance_type    = var.manager_instance_type
  image            = var.hcloud_image
  ssh_public_key   = var.ssh_public_key
  ssh_allowed_cidr = var.ssh_allowed_cidr
  vpc_cidr         = var.vpc_cidr
  user_data        = module.manager_init[count.index].user_data
  tags             = local.common_tags
  hcloud_token     = var.hcloud_token
  domain           = var.domain
  dns_zone         = var.dns_zone
}

module "hetzner_worker_init" {
  source         = "./modules/swarm-worker"
  count          = local.is_hetzner ? var.worker_count : 0
  hostname       = local.workers[count.index].name
  ssh_public_key = var.ssh_public_key
  admin_cidr     = var.ssh_allowed_cidr
  vpc_cidr       = var.vpc_cidr
  manager_ip     = local.is_hetzner && var.manager_count > 0 ? module.hetzner_manager[0].private_ip : ""
  secret_manager = var.secret_manager
}

module "hetzner_worker" {
  source           = "./providers/hetzner"
  count            = local.is_hetzner ? var.worker_count : 0
  name             = local.workers[count.index].name
  role             = "worker"
  region           = var.region
  instance_type    = var.worker_instance_type != "" ? var.worker_instance_type : var.manager_instance_type
  image            = var.hcloud_image
  ssh_public_key   = var.ssh_public_key
  ssh_allowed_cidr = var.ssh_allowed_cidr
  vpc_cidr         = var.vpc_cidr
  user_data        = module.hetzner_worker_init[count.index].user_data
  tags             = local.common_tags
  hcloud_token     = var.hcloud_token
  swarm_manager_ip = local.is_hetzner && var.manager_count > 0 ? module.hetzner_manager[0].private_ip : ""
  depends_on       = [module.hetzner_manager]
}

# --- aws (prod) ---
module "aws_manager" {
  source                = "./providers/aws"
  count                 = local.is_aws ? var.manager_count : 0
  name                  = local.managers[count.index].name
  role                  = "manager"
  region                = var.region
  instance_type         = var.manager_instance_type
  image                 = var.aws_ami_id
  ssh_public_key        = var.ssh_public_key
  ssh_allowed_cidr      = var.ssh_allowed_cidr
  vpc_cidr              = var.vpc_cidr
  user_data             = module.manager_init[count.index].user_data
  tags                  = local.common_tags
  vpc_id                = var.aws_vpc_id
  subnet_id             = var.aws_subnet_id
  instance_profile_name = var.aws_instance_profile_name
}

module "aws_worker_init" {
  source         = "./modules/swarm-worker"
  count          = local.is_aws ? var.worker_count : 0
  hostname       = local.workers[count.index].name
  ssh_public_key = var.ssh_public_key
  admin_cidr     = var.ssh_allowed_cidr
  vpc_cidr       = var.vpc_cidr
  manager_ip     = local.is_aws && var.manager_count > 0 ? module.aws_manager[0].private_ip : ""
  secret_manager = var.secret_manager
}

module "aws_worker" {
  source                = "./providers/aws"
  count                 = local.is_aws ? var.worker_count : 0
  name                  = local.workers[count.index].name
  role                  = "worker"
  region                = var.region
  instance_type         = var.worker_instance_type != "" ? var.worker_instance_type : var.manager_instance_type
  image                 = var.aws_ami_id
  ssh_public_key        = var.ssh_public_key
  ssh_allowed_cidr      = var.ssh_allowed_cidr
  vpc_cidr              = var.vpc_cidr
  user_data             = module.aws_worker_init[count.index].user_data
  tags                  = local.common_tags
  vpc_id                = var.aws_vpc_id
  subnet_id             = var.aws_subnet_id
  instance_profile_name = var.aws_instance_profile_name
  depends_on            = [module.aws_manager]
}


# --- digitalocean (prod) ---
module "digitalocean_manager" {
  source           = "./providers/digitalocean"
  count            = local.is_digitalocean ? var.manager_count : 0
  name             = local.managers[count.index].name
  role             = "manager"
  region           = var.region
  instance_type    = var.manager_instance_type
  image            = var.digitalocean_image
  ssh_public_key   = var.ssh_public_key
  ssh_allowed_cidr = var.ssh_allowed_cidr
  vpc_cidr         = var.vpc_cidr
  user_data        = module.manager_init[count.index].user_data
  tags             = local.common_tags
  vpc_uuid         = var.digitalocean_vpc_uuid
}

module "digitalocean_worker_init" {
  source         = "./modules/swarm-worker"
  count          = local.is_digitalocean ? var.worker_count : 0
  hostname       = local.workers[count.index].name
  ssh_public_key = var.ssh_public_key
  admin_cidr     = var.ssh_allowed_cidr
  vpc_cidr       = var.vpc_cidr
  manager_ip     = local.is_digitalocean && var.manager_count > 0 ? module.digitalocean_manager[0].private_ip : ""
  secret_manager = var.secret_manager
}

module "digitalocean_worker" {
  source           = "./providers/digitalocean"
  count            = local.is_digitalocean ? var.worker_count : 0
  name             = local.workers[count.index].name
  role             = "worker"
  region           = var.region
  instance_type    = var.worker_instance_type != "" ? var.worker_instance_type : var.manager_instance_type
  image            = var.digitalocean_image
  ssh_public_key   = var.ssh_public_key
  ssh_allowed_cidr = var.ssh_allowed_cidr
  vpc_cidr         = var.vpc_cidr
  user_data        = module.digitalocean_worker_init[count.index].user_data
  tags             = local.common_tags
  vpc_uuid         = var.digitalocean_vpc_uuid
  depends_on       = [module.digitalocean_manager]
}
# --- azure (prod) ---
module "azure_manager" {
  source                  = "./providers/azure"
  count                   = local.is_azure ? var.manager_count : 0
  name                    = local.managers[count.index].name
  role                    = "manager"
  region                  = var.region
  instance_type           = var.manager_instance_type
  image                   = ""
  ssh_public_key          = var.ssh_public_key
  ssh_allowed_cidr        = var.ssh_allowed_cidr
  vpc_cidr                = var.vpc_cidr
  user_data               = module.manager_init[count.index].user_data
  tags                    = local.common_tags
  resource_group_name     = var.azure_resource_group_name
  subnet_id               = var.azure_subnet_id
  dns_zone_resource_group = var.azure_dns_zone_resource_group
  domain                  = var.domain
  dns_zone                = var.dns_zone
}

module "azure_worker_init" {
  source         = "./modules/swarm-worker"
  count          = local.is_azure ? var.worker_count : 0
  hostname       = local.workers[count.index].name
  ssh_public_key = var.ssh_public_key
  admin_cidr     = var.ssh_allowed_cidr
  vpc_cidr       = var.vpc_cidr
  manager_ip     = local.is_azure && var.manager_count > 0 ? module.azure_manager[0].private_ip : ""
  secret_manager = var.secret_manager
}

module "azure_worker" {
  source              = "./providers/azure"
  count               = local.is_azure ? var.worker_count : 0
  name                = local.workers[count.index].name
  role                = "worker"
  region              = var.region
  instance_type       = var.worker_instance_type != "" ? var.worker_instance_type : var.manager_instance_type
  image               = ""
  ssh_public_key      = var.ssh_public_key
  ssh_allowed_cidr    = var.ssh_allowed_cidr
  vpc_cidr            = var.vpc_cidr
  user_data           = module.azure_worker_init[count.index].user_data
  tags                = local.common_tags
  resource_group_name = var.azure_resource_group_name
  subnet_id           = var.azure_subnet_id
  depends_on          = [module.azure_manager]
}
