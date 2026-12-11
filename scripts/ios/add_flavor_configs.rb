#!/usr/bin/env ruby
# frozen_string_literal: true

# Phase 630 (D7). Idempotent: adds the staging/prod iOS flavor build configurations,
# base xcconfig references, entitlements wiring and shared schemes to ios/Runner.xcodeproj.
# Re-running it changes nothing. Needs the `xcodeproj` gem (works on Linux):
#   gem install xcodeproj && ruby scripts/ios/add_flavor_configs.rb
# Run from beautica-mobile/.

require 'xcodeproj'

IOS_DIR = File.expand_path('../../ios', __dir__)
PROJECT_PATH = File.join(IOS_DIR, 'Runner.xcodeproj')
FLAVORS = %w[staging prod].freeze
MODES = %w[Debug Profile Release].freeze
ENTITLEMENTS = 'Runner/Runner.entitlements'

project = Xcodeproj::Project.open(PROJECT_PATH)
runner = project.targets.find { |t| t.name == 'Runner' } or abort('Runner target missing')
tests = project.targets.find { |t| t.name == 'RunnerTests' } or abort('RunnerTests target missing')

flutter_group = project.main_group['Flutter'] or abort('Flutter group missing')
runner_group = project.main_group['Runner'] or abort('Runner group missing')

# The Flutter group has no path of its own (children carry `Flutter/<name>`), so pass the
# full relative path as `name`; match on the stored path.
def file_ref(group, name)
  group.files.find { |f| f.path == name } || group.new_file(name)
end

# xcconfig file references (group "Flutter" has path-less name; new_file keeps relative paths).
xcconfig_refs = {}
FLAVORS.each do |flavor|
  xcconfig_refs["Flavor-#{flavor}"] = file_ref(flutter_group, "Flutter/Flavor-#{flavor}.xcconfig")
  MODES.each do |mode|
    xcconfig_refs["#{mode}-#{flavor}"] = file_ref(flutter_group, "Flutter/#{mode}-#{flavor}.xcconfig")
  end
end
file_ref(flutter_group, 'Flutter/Team.xcconfig')
file_ref(runner_group, 'Runner.entitlements')

def ensure_config(project, list, name, base_name)
  existing = list.build_configurations.find { |c| c.name == name }
  return existing if existing

  base = list.build_configurations.find { |c| c.name == base_name } or abort("base #{base_name} missing")
  config = project.new(Xcodeproj::Project::Object::XCBuildConfiguration)
  config.name = name
  list.build_configurations << config
  config.build_settings = Marshal.load(Marshal.dump(base.build_settings))
  config
end

lists = [project.build_configuration_list, runner.build_configuration_list, tests.build_configuration_list]
lists.each do |list|
  FLAVORS.each do |flavor|
    MODES.each { |mode| ensure_config(project, list, "#{mode}-#{flavor}", mode) }
  end
end

# Runner target: base xcconfig, no literal bundle id (comes from Flavor-*.xcconfig), entitlements.
runner.build_configuration_list.build_configurations.each do |config|
  mode, flavor = config.name.split('-', 2)
  ref = flavor ? xcconfig_refs["#{mode}-#{flavor}"] : config.base_configuration_reference
  config.base_configuration_reference = ref
  config.build_settings.delete('PRODUCT_BUNDLE_IDENTIFIER')
  config.build_settings['CODE_SIGN_ENTITLEMENTS'] = ENTITLEMENTS
end

# RunnerTests: neutral id, independent of flavor.
tests.build_configuration_list.build_configurations.each do |config|
  config.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.beautica.app.RunnerTests'
end

project.save

# Shared schemes: clone the default Runner scheme, retarget the build configurations.
schemes_dir = File.join(PROJECT_PATH, 'xcshareddata', 'xcschemes')
template = File.read(File.join(schemes_dir, 'Runner.xcscheme'))
FLAVORS.each do |flavor|
  out = template.gsub(/buildConfiguration = "(Debug|Profile|Release)"/) do
    %(buildConfiguration = "#{Regexp.last_match(1)}-#{flavor}")
  end
  File.write(File.join(schemes_dir, "#{flavor}.xcscheme"), out)
end
puts 'ok'
