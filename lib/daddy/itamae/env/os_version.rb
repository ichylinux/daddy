# Compatibility helper for itamae-plugin-recipe-daddy, whose mysql and
# wkhtmltopdf recipes match this value against "rhel-<major>.<minor>".
#
# The family prefix used to come from the node's platform_family attribute.
# It is now derived from node[:platform] / node[:platform_version], which
# specinfra populates without the deprecated attribute collector, so the
# recipes keep working while this gem no longer installs it.
def os_version
  family = case node[:platform].to_s
           when 'debian', 'ubuntu', 'linuxmint' then 'debian'
           when 'redhat', 'rhel', 'centos', 'fedora', 'almalinux', 'rocky' then 'rhel'
           else node[:platform].to_s
           end

  "#{family}-#{node[:platform_version]}"
end
