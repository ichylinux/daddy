require 'minitest/autorun'

# The platform detection lives in a recipe so that it works under mitamae,
# which cannot require files from lib/. The recipe only relies on node[],
# so it can be evaluated with a small stand-in for itamae's node object.
class PkgPlatformTest < Minitest::Test
  RECIPE = ::File.expand_path('../itamae/environments/lib/pkg_platform.rb', __dir__)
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

  def test_unknown_platform_without_marker_files_raises
    with_markers do
      error = assert_raises(RuntimeError) { resolve(platform: 'unknown-os') }
      assert_match(/サポートしていない/, error.message)
    end
  end

  # Under `itamae docker` the platform is detected in the container while this
  # recipe runs on the host, so the host's markers must not be consulted.
  def test_unknown_platform_on_docker_target_ignores_host_markers
    with_docker('1') do
      with_file_exist(->(path) { [DEBIAN_MARKER, REDHAT_MARKER].include?(path) }) do
        error = assert_raises(RuntimeError) { resolve(platform: 'kali') }
        assert_match(/Docker の対象/, error.message)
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
end
