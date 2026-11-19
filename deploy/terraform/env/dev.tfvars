# dev: stood up to test an infrastructure change, torn down after (docs/azure/BUILD.md).
env         = "dev"
max_servers = 2
# This subscription may have one Container Apps environment in all, and it is prod's.
host_environment = {
  name           = "cae-qsj-prod-eus2"
  resource_group = "rg-qsj-prod"
}
