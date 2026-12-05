locals {
  hostname = var.name
  tags     = merge(var.tags, { Name = var.name, Role = var.role, ManagedBy = "terraform", Stack = "obs-stack" })
}

resource "azurerm_public_ip" "this" {
  name                = "${var.name}-pip"
  location            = var.region
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.tags
}

resource "azurerm_network_security_group" "this" {
  name                = "${var.name}-nsg"
  location            = var.region
  resource_group_name = var.resource_group_name
  tags                = local.tags

  security_rule {
    name                       = "ssh-admin"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = var.ssh_allowed_cidr
    destination_address_prefix = "*"
  }

  dynamic "security_rule" {
    for_each = var.role == "manager" ? { http = 80, https = 443 } : {}
    content {
      name                       = "public-${security_rule.key}"
      priority                   = security_rule.value == 80 ? 110 : 120
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = tostring(security_rule.value)
      source_address_prefix      = "*"
      destination_address_prefix = "*"
    }
  }

  security_rule {
    name                       = "swarm-2377"
    priority                   = 200
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "2377"
    source_address_prefix      = var.vpc_cidr
    destination_address_prefix = "*"
  }
  security_rule {
    name                       = "swarm-7946-tcp"
    priority                   = 210
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "7946"
    source_address_prefix      = var.vpc_cidr
    destination_address_prefix = "*"
  }
  security_rule {
    name                       = "swarm-7946-udp"
    priority                   = 220
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Udp"
    source_port_range          = "*"
    destination_port_range     = "7946"
    source_address_prefix      = var.vpc_cidr
    destination_address_prefix = "*"
  }
  security_rule {
    name                       = "swarm-4789-udp"
    priority                   = 230
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Udp"
    source_port_range          = "*"
    destination_port_range     = "4789"
    source_address_prefix      = var.vpc_cidr
    destination_address_prefix = "*"
  }
}

resource "azurerm_network_interface" "this" {
  name                = "${var.name}-nic"
  location            = var.region
  resource_group_name = var.resource_group_name
  tags                = local.tags

  ip_configuration {
    name                          = "primary"
    subnet_id                     = var.subnet_id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.this.id
  }
}

resource "azurerm_network_interface_security_group_association" "this" {
  network_interface_id      = azurerm_network_interface.this.id
  network_security_group_id = azurerm_network_security_group.this.id
}

module "cloudinit" {
  source         = "../../modules/cloudinit"
  role           = var.role
  hostname       = local.hostname
  ssh_public_key = var.ssh_public_key
  admin_cidr     = var.ssh_allowed_cidr
  vpc_cidr       = var.vpc_cidr
  private_ip     = ""
  manager_ip     = var.swarm_manager_ip
  secret_manager = var.secret_manager
}

resource "azurerm_linux_virtual_machine" "this" {
  name                            = var.name
  location                        = var.region
  resource_group_name             = var.resource_group_name
  size                            = var.instance_type
  admin_username                  = var.admin_username
  disable_password_authentication = true
  network_interface_ids           = [azurerm_network_interface.this.id]
  custom_data                     = base64encode(module.cloudinit.user_data)
  tags                            = local.tags

  admin_ssh_key {
    username   = var.admin_username
    public_key = var.ssh_public_key
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
    disk_size_gb         = 40
  }

  source_image_reference {
    publisher = var.image_reference.publisher
    offer     = var.image_reference.offer
    sku       = var.image_reference.sku
    version   = var.image_reference.version
  }

  identity {
    type = "SystemAssigned"
  }

  lifecycle {
    ignore_changes = [custom_data]
  }
}

# Optional Azure DNS A record.
resource "azurerm_dns_a_record" "this" {
  count               = (var.domain != "" && var.dns_zone != "" && var.dns_zone_resource_group != "") ? 1 : 0
  name                = split(".", var.domain)[0]
  zone_name           = var.dns_zone
  resource_group_name = var.dns_zone_resource_group
  ttl                 = 300
  records             = [azurerm_public_ip.this.ip_address]
  tags                = local.tags
}
