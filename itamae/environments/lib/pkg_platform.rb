# Detects the package-manager platform of the machine being set up and exposes
# it as node[:pkg_platform] (:debian or :redhat).
#
# node[:platform] is preferred because it reflects the distribution of the
# target machine: under `itamae local` it comes from specinfra's
# host_inventory, and under `itamae docker` it is detected by running commands
# inside the container. This recipe, however, is evaluated on the host. The
# marker files below therefore describe the host and are only used when the
# target is local; `mitamae local` does not always populate node[:platform], so
# the fallback stays for that case.
platforms = [node[:platform]].map { |v| v.to_s }.reject { |v| v.empty? }
debian = platforms.any? { |f| %w[debian ubuntu linuxmint].include?(f) }
redhat = platforms.any? { |f| %w[redhat rhel centos fedora almalinux rocky].include?(f) }

# dad.rake sets DOCKER=1 for `itamae docker`, but this recipe still runs on the
# host. Only the itamae docker backend means the target OS is remote.
remote_target = respond_to?(:runner) && runner.respond_to?(:backend) &&
  runner.backend.class.name.to_s.end_with?('Docker')

if !debian && !redhat && !remote_target
  debian = ::File.exist?('/etc/debian_version')
  redhat = ::File.exist?('/etc/redhat-release')
end

node[:pkg_platform] = if debian && redhat
  raise "Debian 系と Red Hat 系のプラットフォームが混在しています: #{platforms.join(', ')}"
elsif debian
  :debian
elsif redhat
  :redhat
elsif remote_target
  raise "Docker の対象でパッケージ方式を判定できませんでした: #{platforms.join(', ')}"
else
  raise 'サポートしていないプラットフォームです（Debian 系または Red Hat 系のみ対応）'
end
