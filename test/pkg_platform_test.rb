require 'minitest/autorun'

# The platform detection lives in a recipe so that it works under mitamae,
# which cannot require files from lib/. The recipe only relies on node[],
# so it can be evaluated with a small stand-in for itamae's node object.
class PkgPlatformTest < Minitest::Test
  RECIPE = ::File.expand_path('../itamae/environments/lib/pkg_platform.rb', __dir__)
  OS_VERSION_HELPER = ::File.expand_path('../lib/daddy/itamae/env/os_version.rb', __dir__)
  DEBIAN_MARKER = '/etc/debian_version'
  REDHAT_MARKER = '/etc/redhat-release'

  class Node
    def initialize(attributes = {})
      @attributes = attributes
    end

    def [](key)
      @attributes[key]
    end

    def []=(key, value)
      @attributes[key] = value
    end
  end

  # Stand-ins for itamae's recipe context and docker backend.
  class FakeDocker; end

  class FakeLocal; end

  class FakeRunner
    attr_reader :backend

    def initialize(backend)
      @backend = backend
    end
  end

  def resolve(attributes = {})
    node = Node.new(attributes)
    eval(::File.read(RECIPE), binding, RECIPE, 1)
    node[:pkg_platform]
  end

  # Keeps the markers of the machine running the tests out of the expectations.
  def with_markers(debian: false, redhat: false)
    file_exist = ::File.method(:exist?)
    stub = lambda do |path|
      case path
      when DEBIAN_MARKER then debian
      when REDHAT_MARKER then redhat
      else file_exist.call(path)
      end
    end

    with_docker(nil) do
      with_file_exist(stub) { yield }
    end
  end

  # minitest 6 no longer ships minitest/mock, so stub File.exist? locally.
  def with_file_exist(replacement)
    original = ::File.method(:exist?)
    verbose = $VERBOSE
    $VERBOSE = nil
    begin
      ::File.singleton_class.send(:define_method, :exist?, replacement)
      yield
    ensure
      ::File.singleton_class.send(:define_method, :exist?, original)
      $VERBOSE = verbose
    end
  end

  def with_docker(value)
    previous = ENV['DOCKER']
    ENV['DOCKER'] = value
    yield
  ensure
    ENV['DOCKER'] = previous
  end

  def with_runner(fake)
    define_singleton_method(:runner) { fake }
    yield
  ensure
    singleton_class.send(:remove_method, :runner)
  end

  def test_debian_from_ubuntu
    assert_equal :debian, resolve(platform: 'ubuntu')
  end

  def test_debian_from_debian
    assert_equal :debian, resolve(platform: 'debian')
  end

  def test_redhat_from_redhat
    assert_equal :redhat, resolve(platform: 'redhat')
  end

  def test_redhat_from_fedora
    assert_equal :redhat, resolve(platform: 'fedora')
  end

  def test_unknown_platform_falls_back_to_debian_marker
    with_markers(debian: true) do
      assert_equal :debian, resolve(platform: 'unknown-os')
    end
  end

  def test_unknown_platform_falls_back_to_redhat_marker
    with_markers(redhat: true) do
      assert_equal :redhat, resolve(platform: 'unknown-os')
    end
  end

  # mitamae local may not populate platform at all.
  def test_missing_platform_falls_back_to_debian_marker
    with_markers(debian: true) do
      assert_equal :debian, resolve(platform: nil)
    end
  end

  def test_missing_platform_falls_back_to_redhat_marker
    with_markers(redhat: true) do
      assert_equal :redhat, resolve(platform: nil)
    end
  end

  def test_missing_platform_without_marker_files_raises
    with_markers do
      error = assert_raises(RuntimeError) { resolve(platform: nil) }
      assert_match(/サポートしていない/, error.message)
    end
  end

  def test_unknown_platform_without_marker_files_raises
    with_markers do
      error = assert_raises(RuntimeError) { resolve(platform: 'unknown-os') }
      assert_match(/サポートしていない/, error.message)
    end
  end

  # dad.rake may leave DOCKER=1 in the environment even when the backend is local.
  def test_unknown_platform_with_docker_env_on_local_target_uses_markers
    with_docker('1') do
      with_file_exist(->(path) { path == DEBIAN_MARKER }) do
        assert_equal :debian, resolve(platform: 'unknown-os')
      end
    end
  end

  def test_missing_platform_with_docker_env_on_local_target_uses_markers
    with_docker('1') do
      with_file_exist(->(path) { path == REDHAT_MARKER }) do
        assert_equal :redhat, resolve(platform: nil)
      end
    end
  end

  # A known local backend wins over an inherited DOCKER variable.
  def test_local_backend_with_inherited_docker_env_uses_markers
    with_docker('1') do
      with_file_exist(->(path) { path == DEBIAN_MARKER }) do
        with_runner(FakeRunner.new(FakeLocal.new)) do
          assert_equal :debian, resolve(platform: 'kali')
        end
      end
    end
  end

  # `itamae docker` invoked directly has no ENV['DOCKER'], so the backend type
  # is also inspected.
  def test_unknown_platform_with_docker_backend_ignores_host_markers
    with_docker(nil) do
      with_file_exist(->(path) { [DEBIAN_MARKER, REDHAT_MARKER].include?(path) }) do
        with_runner(FakeRunner.new(FakeDocker.new)) do
          error = assert_raises(RuntimeError) { resolve(platform: 'kali') }
          assert_match(/Docker の対象/, error.message)
        end
      end
    end
  end

  # platform_family is no longer an input of the detection.
  def test_ignores_platform_family
    assert_equal :debian, resolve(platform: 'ubuntu', platform_family: 'rhel')
  end

  # Integration: real Itamae::Runner and Itamae::Backend::Local (no docker daemon).
  # Pins that the recipe sees `runner.backend` through the real EvalContext and
  # that the class-name check agrees with the real backend classes.
  def with_real_local_runner(node_attributes)
    require 'itamae'
    require 'json'
    require 'tmpdir'

    Dir.mktmpdir('pkg_platform_test') do |dir|
      node_json = ::File.join(dir, 'node.json')
      ::File.write(node_json, JSON.generate(node_attributes))
      logger_level = Itamae.logger.level
      Itamae.logger.level = ::Logger::FATAL
      begin
        backend = Itamae::Backend.create(:local, shell: '/bin/sh')
        runner = Itamae::Runner.new(backend, node_json: [node_json], tmp_dir: ::File.join(dir, 'tmp'))
        yield runner
      ensure
        Itamae.logger.level = logger_level
      end
    end
  end

  def test_real_docker_backend_class_name_ends_with_docker
    require 'itamae'
    assert_match(/Docker\z/, Itamae::Backend::Docker.name)
    refute_match(/Docker\z/, Itamae::Backend::Local.name)
  end

  # The real Docker backend class (allocated without starting a container)
  # must be recognised as a remote target, so host markers are not read.
  def test_real_docker_backend_class_ignores_host_markers
    require 'itamae'
    docker_backend = Itamae::Backend::Docker.allocate
    with_docker(nil) do
      with_file_exist(->(path) { [DEBIAN_MARKER, REDHAT_MARKER].include?(path) }) do
        with_runner(FakeRunner.new(docker_backend)) do
          error = assert_raises(RuntimeError) { resolve(platform: 'kali') }
          assert_match(/Docker の対象/, error.message)
        end
      end
    end
  end

  def test_real_local_runner_with_inherited_docker_env_uses_node_platform
    with_real_local_runner('platform' => 'ubuntu') do |runner|
      assert_match(/Local\z/, runner.backend.class.name)
      with_docker('1') do
        runner.load_recipes([RECIPE])
      end
      assert_equal :debian, runner.node[:pkg_platform]
    end
  end

  def test_real_local_runner_with_inherited_docker_env_falls_back_to_host_markers
    with_real_local_runner('platform' => 'unknown-os') do |runner|
      with_docker('1') do
        with_file_exist(->(path) { path == REDHAT_MARKER }) do
          runner.load_recipes([RECIPE])
        end
      end
      assert_equal :redhat, runner.node[:pkg_platform]
    end
  end

  def test_os_version_helper_builds_rhel_string_without_name_error
    inventory = Node.new(platform: 'redhat', platform_version: '8.10')
    define_singleton_method(:node) { inventory }
    eval(::File.read(OS_VERSION_HELPER), binding, OS_VERSION_HELPER, 1)
    assert_equal 'rhel-8.10', os_version
  ensure
    singleton_class.send(:remove_method, :node)
  end
end