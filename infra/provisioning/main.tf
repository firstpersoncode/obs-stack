# Convenience composition. Terraform cannot select a provider dynamically;
# this root module is a placeholder. Instantiate providers/<name> directly,
# or wire conditional module blocks here during implementation (t_ab1ab05d).
#
# Example:
# module "node" {
#   source = "./providers/hetzner"
#   ...
# }
