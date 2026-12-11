# Prepares the generated iOS Xcode project (run from the repo root):
#  - links and embeds ios/Frameworks/SoftphoneCore.xcframework (our native core)
#  - with IOS_PROFILE_NAME set: manual App Store signing for Release/Profile
# Needs the xcodeproj gem (MIT, part of CocoaPods).
require 'xcodeproj'

proj_path = 'app/ios/Runner.xcodeproj'
fw_rel = 'Frameworks/SoftphoneCore.xcframework' # relative to app/ios

project = Xcodeproj::Project.open(proj_path)
target = project.targets.find { |t| t.name == 'Runner' } or abort('Runner target not found')

group = project.main_group['Frameworks'] || project.main_group.new_group('Frameworks')
ref = project.files.find { |f| f.path.to_s.end_with?('SoftphoneCore.xcframework') }
unless ref
  ref = group.new_reference(fw_rel)
  ref.source_tree = 'SOURCE_ROOT'
  ref.path = fw_rel
end

# link
unless target.frameworks_build_phase.files_references.include?(ref)
  target.frameworks_build_phase.add_file_reference(ref, true)
end

# embed (+ sign on copy)
embed = target.copy_files_build_phases.find { |p| p.symbol_dst_subfolder_spec == :frameworks }
unless embed
  embed = target.new_copy_files_build_phase('Embed Frameworks')
  embed.symbol_dst_subfolder_spec = :frameworks
end
unless embed.files_references.include?(ref)
  bf = embed.add_file_reference(ref, true)
  bf.settings = { 'ATTRIBUTES' => %w[CodeSignOnCopy RemoveHeadersOnCopy] }
end

profile = ENV['IOS_PROFILE_NAME'].to_s
unless profile.empty?
  target.build_configurations.each do |c|
    next unless %w[Release Profile].include?(c.name)
    s = c.build_settings
    s['CODE_SIGN_STYLE'] = 'Manual'
    s['DEVELOPMENT_TEAM'] = ENV.fetch('APPLE_TEAM_ID')
    s['CODE_SIGN_IDENTITY'] = 'Apple Distribution'
    s['CODE_SIGN_IDENTITY[sdk=iphoneos*]'] = 'Apple Distribution'
    s['PROVISIONING_PROFILE_SPECIFIER'] = profile
  end
end

project.save
puts "ios_xcode: core embedded#{profile.empty? ? '' : ", signing with profile \"#{profile}\""}"
