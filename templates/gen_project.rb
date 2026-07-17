#!/usr/bin/env ruby
# Generic .xcodeproj generator for a macOS SwiftUI app + optional widget
# extension. Copy into <repo>/scripts/, set the EDIT ME block, delete the
# widget section if you have no extension. The .xcodeproj is disposable —
# gitignore it, regenerate on every build, never hand-edit in Xcode.
#
# Expected layout:  <AppName>/<AppName>App.swift + <AppName>.entitlements
#                   <ExtName>/<ExtName>.swift + Info.plist + .entitlements
# Run from repo root: ruby scripts/gen_project.rb
require 'xcodeproj'
require 'fileutils'

# ---- EDIT ME ---------------------------------------------------------------
APP_NAME = 'MyApp'
EXT_NAME = 'MyAppWidget'                 # nil if no widget extension
DEPLOY   = '14.0'
# Bundle IDs must be unique to YOUR team (com.example.* fails registration).
PREFIX   = ENV['BUNDLE_PREFIX'] || 'com.yourname.myapp'
# ----------------------------------------------------------------------------

ROOT = Dir.pwd
proj_path = File.join(ROOT, "#{APP_NAME}.xcodeproj")
FileUtils.rm_rf(proj_path)
project = Xcodeproj::Project.new(proj_path)

# Fresh build version every regen: chronod caches widget descriptors keyed by
# bundle version — identical versions mean stale (even wrong-type) descriptors.
BUILD_VERSION = Time.now.strftime('%Y%m%d.%H%M%S')

def common(bc, extra = {})
  s = bc.build_settings
  s['MACOSX_DEPLOYMENT_TARGET'] = DEPLOY
  s['SWIFT_VERSION'] = '5.0'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['MARKETING_VERSION'] = '1.0'
  s['CURRENT_PROJECT_VERSION'] = BUILD_VERSION
  # No CODE_SIGN_IDENTITY override: App Group entitlements need a real
  # Apple Development cert, so let automatic signing pick it. Pass
  # DEVELOPMENT_TEAM + -allowProvisioningUpdates on the xcodebuild line.
  s['GENERATE_INFOPLIST_FILE'] = 'YES'
  s['ENABLE_HARDENED_RUNTIME'] = 'YES'
  extra.each { |k, v| s[k] = v }
end

# --- Widget extension target (build/embed first; delete if EXT_NAME nil) ---
if EXT_NAME
  ext = project.new_target(:app_extension, EXT_NAME, :osx, DEPLOY)
  ext.build_configurations.each do |bc|
    common(bc,
      'PRODUCT_BUNDLE_IDENTIFIER' => "#{PREFIX}.widget",
      # Widget needs a checked-in Info.plist carrying
      # NSExtensionPointIdentifier = com.apple.widgetkit-extension —
      # generated Info.plists can't express it.
      'INFOPLIST_FILE' => "#{EXT_NAME}/Info.plist",
      'CODE_SIGN_ENTITLEMENTS' => "#{EXT_NAME}/#{EXT_NAME}.entitlements",
      'INFOPLIST_KEY_CFBundleDisplayName' => APP_NAME)
  end
  ext_group = project.new_group(EXT_NAME, EXT_NAME)
  ext.add_file_references(
    Dir.glob("#{EXT_NAME}/*.swift").map { |f| ext_group.new_reference(File.basename(f)) })
end

# --- Main app target ---
app = project.new_target(:application, APP_NAME, :osx, DEPLOY)
app.build_configurations.each do |bc|
  common(bc,
    'PRODUCT_BUNDLE_IDENTIFIER' => PREFIX,
    'CODE_SIGN_ENTITLEMENTS' => "#{APP_NAME}/#{APP_NAME}.entitlements",
    'INFOPLIST_KEY_NSHumanReadableCopyright' => '',
    'INFOPLIST_KEY_LSApplicationCategoryType' => 'public.app-category.utilities')
end
app_group = project.new_group(APP_NAME, APP_NAME)
app.add_file_references(
  Dir.glob("#{APP_NAME}/*.swift").map { |f| app_group.new_reference(File.basename(f)) })

# --- Embed the appex into the app's PlugIns ---
if EXT_NAME
  app.add_dependency(ext)
  embed = app.new_copy_files_build_phase('Embed App Extensions')
  embed.symbol_dst_subfolder_spec = :plug_ins
  embed.add_file_reference(ext.product_reference).tap do |bf|
    bf.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
  end
end

project.save
puts "Generated #{proj_path}"
