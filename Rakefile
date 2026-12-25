require 'pathname'
require 'fileutils'
require 'time'
require 'erb'
require 'pp'
require 'digest'

APP_SHORT_NAME = 'LimeChat'
APP_NAME = APP_SHORT_NAME + '.app'
ROOT_PATH = Pathname.new(__FILE__).dirname
BUILD_PATH = ROOT_PATH + 'build/Release'
BUILT_APP_PATH = BUILD_PATH + APP_NAME
LEGACY_PROFILE_BUILD_PATH = ROOT_PATH + 'build/LegacyProfile'
LEGACY_PROFILE_APP_PATH = LEGACY_PROFILE_BUILD_PATH + APP_NAME
RELEASE_BUILD_PATH = BUILT_APP_PATH
README_PATH = ROOT_PATH + 'README.md'
GPL_PATH = ROOT_PATH + 'GPL.txt'
SPARKLE_LICENSE_PATH = ROOT_PATH + 'Frameworks/Sparkle-LICENSE.txt'
PRERELEASE_NOTICE_PATH = ROOT_PATH + 'DISTRIBUTION-NOTICE.md'
PACKAGES_PATH = ROOT_PATH + 'Packages'
WEB_PATH = ROOT_PATH + 'web'
TEMPLATES_PATH = WEB_PATH + 'templates'
APPCAST_TEMPLATE_PATH = TEMPLATES_PATH + 'appcast.rxml'
APPCAST_PATH = WEB_PATH + 'appcast.xml'
TMP_PATH = Pathname.new("/tmp/#{APP_SHORT_NAME}_build_image")

# Architectures to build and verify. Universal by default; use e.g.
# `ARCHS=arm64 rake verify` for an Apple silicon only build.
BUILD_ARCHS = (ENV['ARCHS'] || 'arm64 x86_64').split
BUILD_ARCH_LABEL = BUILD_ARCHS.sort == %w[arm64 x86_64] ? 'universal' : BUILD_ARCHS.sort.join('-')
BUILD_ARCHS_SETTING = %(ARCHS="#{BUILD_ARCHS.join(' ')}")

# The project targets macOS 11.0, but newer Xcode releases no longer support that
# deployment target. `MACOSX_DEPLOYMENT_TARGET=12.0 rake verify` overrides it for a build.
DEPLOYMENT_TARGET_SETTING = ENV['MACOSX_DEPLOYMENT_TARGET'].to_s.empty? ? '' : %(MACOSX_DEPLOYMENT_TARGET="#{ENV['MACOSX_DEPLOYMENT_TARGET']}")


task :default => :build

task :clean do |t|
  FileUtils.rm_rf(ROOT_PATH + 'build')
end

desc 'Build a macOS release without code signing (Universal by default; ARCHS=arm64 for Apple silicon only)'
task :build do |t|
  sh [
    'xcodebuild',
    "-project #{APP_SHORT_NAME}.xcodeproj",
    "-scheme #{APP_SHORT_NAME}",
    '-configuration Release',
    '-sdk macosx',
    "-destination 'generic/platform=macOS'",
    %(-derivedDataPath "#{ROOT_PATH + 'build/DerivedData'}"),
    BUILD_ARCHS_SETTING,
    DEPLOYMENT_TARGET_SETTING,
    'ONLY_ACTIVE_ARCH=NO',
    'CODE_SIGNING_ALLOWED=NO',
    version_build_settings,
    %(CONFIGURATION_BUILD_DIR="#{BUILD_PATH}"),
    'build',
  ].flatten.join(' ')
end

desc 'Build and verify the expected architecture slices (see ARCHS)'
task :verify => :build do |t|
  executable_path = BUILT_APP_PATH + 'Contents/MacOS' + APP_SHORT_NAME
  sparkle_path = BUILT_APP_PATH + 'Contents/Frameworks/Sparkle.framework'
  sparkle_executable_path = sparkle_path + 'Sparkle'
  sh "lipo \"#{executable_path}\" -verify_arch #{BUILD_ARCHS.join(' ')}"
  sh "file \"#{executable_path}\""
  sh "lipo \"#{sparkle_executable_path}\" -verify_arch #{BUILD_ARCHS.join(' ')}"
  sh "otool -L \"#{executable_path}\" | grep '@rpath/Sparkle.framework'"
  sh "strings \"#{executable_path}\" | grep -q 'timeIntervalFromISO8601String'"
end

desc 'Build an unsandboxed local test app that uses the legacy App Store profile'
task :build_legacy_profile do |t|
  sh [
    'xcodebuild',
    "-project #{APP_SHORT_NAME}.xcodeproj",
    "-scheme #{APP_SHORT_NAME}",
    '-configuration Release',
    '-sdk macosx',
    "-destination 'generic/platform=macOS'",
    %(-derivedDataPath "#{ROOT_PATH + 'build/LegacyProfileDerivedData'}"),
    BUILD_ARCHS_SETTING,
    DEPLOYMENT_TARGET_SETTING,
    'ONLY_ACTIVE_ARCH=NO',
    'CODE_SIGNING_ALLOWED=NO',
    'GCC_PREPROCESSOR_DEFINITIONS="TARGET_APP_STORE"',
    'INFOPLIST_FILE="Others/AppStore/Info-AppStore.plist"',
    'PRODUCT_BUNDLE_IDENTIFIER="net.limechat.LimeChat-AppStore"',
    %(CONFIGURATION_BUILD_DIR="#{LEGACY_PROFILE_BUILD_PATH}"),
    'build',
  ].join(' ')
end

desc 'Ad-hoc sign the local legacy-profile test app'
task :legacy_profile => :build_legacy_profile do |t|
  sparkle_path = LEGACY_PROFILE_APP_PATH + 'Contents/Frameworks/Sparkle.framework'
  sparkle_version_path = sparkle_path + 'Versions/B'
  sh "codesign --force --sign - \"#{sparkle_version_path + 'XPCServices/Installer.xpc'}\""
  sh "codesign --force --sign - --preserve-metadata=entitlements \"#{sparkle_version_path + 'XPCServices/Downloader.xpc'}\""
  sh "codesign --force --sign - \"#{sparkle_version_path + 'Autoupdate'}\""
  sh "codesign --force --sign - \"#{sparkle_version_path + 'Updater.app'}\""
  sh "codesign --force --sign - \"#{sparkle_path}\""
  sh "codesign --force --sign - \"#{LEGACY_PROFILE_APP_PATH}\""
  sh "codesign --verify --deep --strict --verbose=2 \"#{LEGACY_PROFILE_APP_PATH}\""
  sh "lipo \"#{LEGACY_PROFILE_APP_PATH + 'Contents/MacOS' + APP_SHORT_NAME}\" -verify_arch #{BUILD_ARCHS.join(' ')}"
end

desc 'Run isolated IRC message parser tests'
task :test_irc_message do |t|
  test_path = ROOT_PATH + 'build/Tests'
  test_path.mkpath
  test_binary = test_path + 'IRCMessageTests'
  sources = [
    ROOT_PATH + 'Tests/IRCMessageTests.m',
    ROOT_PATH + 'Classes/IRC/IRCMessage.m',
    ROOT_PATH + 'Classes/IRC/IRCPrefix.m',
    ROOT_PATH + 'Classes/Helpers/NSDateHelper.m',
    ROOT_PATH + 'Classes/Helpers/NSStringHelper.m',
    ROOT_PATH + 'Classes/Helpers/UnicodeHelper.m',
  ]

  sh [
    'xcrun clang',
    '-fobjc-arc',
    '-framework Foundation',
    %(-I"#{ROOT_PATH + 'Classes/IRC'}"),
    %(-I"#{ROOT_PATH + 'Classes/Helpers'}"),
    sources.map { |source| %("#{source}") },
    %(-o "#{test_binary}"),
  ].flatten.join(' ')
  sh "\"#{test_binary}\""
end

desc 'Run isolated input history tests'
task :test_input_history do |t|
  test_path = ROOT_PATH + 'build/Tests'
  test_path.mkpath
  test_binary = test_path + 'InputHistoryTests'
  sources = [
    ROOT_PATH + 'Tests/InputHistoryTests.m',
    ROOT_PATH + 'Classes/Library/InputHistory.m',
  ]

  sh [
    'xcrun clang',
    '-fobjc-arc',
    '-framework Cocoa',
    %(-I"#{ROOT_PATH + 'Classes/Library'}"),
    sources.map { |source| %("#{source}") },
    %(-o "#{test_binary}"),
  ].flatten.join(' ')
  sh "\"#{test_binary}\""
end

desc 'Run the Network.framework TCP listener and client loopback test'
task :test_tcp_transport do |t|
  test_path = ROOT_PATH + 'build/Tests'
  test_path.mkpath
  test_binary = test_path + 'TCPTransportTests'
  sources = [
    ROOT_PATH + 'Tests/TCPTransportTests.m',
    ROOT_PATH + 'Classes/Library/TCPClient.m',
    ROOT_PATH + 'Classes/Library/TCPServer.m',
  ]

  sh [
    'xcrun clang',
    '-fobjc-arc',
    '-framework Cocoa',
    '-framework Network',
    '-framework Security',
    '-framework SystemConfiguration',
    '-framework CFNetwork',
    %(-I"#{ROOT_PATH + 'Classes/Library'}"),
    sources.map { |source| %("#{source}") },
    %(-o "#{test_binary}"),
  ].flatten.join(' ')
  sh "\"#{test_binary}\""
end

desc 'Run isolated YAML parser and ARC ownership tests'
task :test_yaml do |t|
  test_path = ROOT_PATH + 'build/Tests'
  test_path.mkpath
  test_binary = test_path + 'YAMLTests'
  yaml_path = ROOT_PATH + 'Classes/Library/YAML'
  syck_path = yaml_path + 'syck'
  c_sources = %w[bytecode.c emitter.c gram.c handler.c implicit.c node.c syck.c syck_st.c token.c yaml2byte.c].map {
    |source| syck_path + source
  }
  sources = [
    ROOT_PATH + 'Tests/YAMLTests.m',
    yaml_path + 'SyckInput.m',
    yaml_path + 'YAMLCategories.m',
    ROOT_PATH + 'Classes/Helpers/GTMBase64.m',
    *c_sources,
  ]

  sh [
    'xcrun clang',
    '-std=c23',
    '-fsyntax-only',
    %(-I"#{syck_path}"),
    c_sources.map { |source| %("#{source}") },
  ].flatten.join(' ')

  sh [
    'xcrun clang',
    '-fobjc-arc',
    '-framework Cocoa',
    %(-include "#{ROOT_PATH + 'Others/LimeChat_Prefix.pch'}"),
    %(-I"#{yaml_path}"),
    %(-I"#{syck_path}"),
    %(-I"#{ROOT_PATH + 'Classes/Helpers'}"),
    sources.map { |source| %("#{source}") },
    %(-o "#{test_binary}"),
  ].flatten.join(' ')
  sh "\"#{test_binary}\""
end

desc 'Run isolated key code translation tests'
task :test_key_code_translator do |t|
  test_path = ROOT_PATH + 'build/Tests'
  test_path.mkpath
  test_binary = test_path + 'KeyCodeTranslatorTests'
  sources = [
    ROOT_PATH + 'Tests/KeyCodeTranslatorTests.m',
    ROOT_PATH + 'Classes/Views/KeyRecorder/KeyCodeTranslator.m',
  ]

  sh [
    'xcrun clang',
    '-fobjc-arc',
    '-framework Cocoa',
    '-framework CoreGraphics',
    %(-I"#{ROOT_PATH + 'Classes/Views/KeyRecorder'}"),
    sources.map { |source| %("#{source}") },
    %(-o "#{test_binary}"),
  ].flatten.join(' ')
  sh "\"#{test_binary}\""
end

desc 'Run DCC received-file-name sanitization tests'
task :test_dcc_filename do |t|
  test_path = ROOT_PATH + 'build/Tests'
  test_path.mkpath
  test_binary = test_path + 'DCCFileNameTests'
  sources = [
    ROOT_PATH + 'Tests/DCCFileNameTests.m',
    ROOT_PATH + 'Classes/Helpers/NSStringHelper.m',
    ROOT_PATH + 'Classes/Helpers/UnicodeHelper.m',
  ]

  sh [
    'xcrun clang',
    '-fobjc-arc',
    '-framework Foundation',
    %(-I"#{ROOT_PATH + 'Classes/Helpers'}"),
    sources.map { |source| %("#{source}") },
    %(-o "#{test_binary}"),
  ].flatten.join(' ')
  sh "\"#{test_binary}\""
end

desc 'Run DCC peer address, link scheme and related network safety tests'
task :test_network_safety do |t|
  test_path = ROOT_PATH + 'build/Tests'
  test_path.mkpath
  test_binary = test_path + 'NetworkSafetyTests'
  sources = [
    ROOT_PATH + 'Tests/NetworkSafetyTests.m',
    ROOT_PATH + 'Classes/Helpers/NSStringHelper.m',
    ROOT_PATH + 'Classes/Helpers/UnicodeHelper.m',
  ]

  sh [
    'xcrun clang',
    '-fobjc-arc',
    '-framework Foundation',
    %(-I"#{ROOT_PATH + 'Classes/Helpers'}"),
    sources.map { |source| %("#{source}") },
    %(-o "#{test_binary}"),
  ].flatten.join(' ')
  sh "\"#{test_binary}\""
end

desc 'Run all isolated regression tests'
task :test => [
  :test_irc_message,
  :test_input_history,
  :test_tcp_transport,
  :test_yaml,
  :test_key_code_translator,
  :test_dcc_filename,
  :test_network_safety,
]

desc 'Ad-hoc sign an unsandboxed local build with Hardened Runtime'
task :sign_ad_hoc => :build do |t|
  sparkle_path = BUILT_APP_PATH + 'Contents/Frameworks/Sparkle.framework'
  sparkle_version_path = sparkle_path + 'Versions/B'
  sh "codesign --force --sign - --options runtime \"#{sparkle_version_path + 'XPCServices/Installer.xpc'}\""
  sh "codesign --force --sign - --options runtime --preserve-metadata=entitlements \"#{sparkle_version_path + 'XPCServices/Downloader.xpc'}\""
  sh "codesign --force --sign - --options runtime \"#{sparkle_version_path + 'Autoupdate'}\""
  sh "codesign --force --sign - --options runtime \"#{sparkle_version_path + 'Updater.app'}\""
  sh "codesign --force --sign - --options runtime \"#{sparkle_path}\""
  sh "codesign --force --sign - --options runtime --entitlements Resources/LimeChat-AdHoc.entitlements \"#{BUILT_APP_PATH}\""
  sh "codesign --verify --deep --strict --verbose=2 \"#{BUILT_APP_PATH}\""
end

desc 'Create a clearly labelled, non-notarized GitHub beta ZIP'
task :package_prerelease => :sign_ad_hoc do |t|
  version = prerelease_version
  package_name = "#{APP_SHORT_NAME}-#{version}-macOS-#{BUILD_ARCH_LABEL}-ad-hoc"
  package_directory = ROOT_PATH + 'build' + package_name
  archive_path = PACKAGES_PATH + "#{package_name}.zip"
  checksum_path = Pathname.new("#{archive_path}.sha256")

  package_directory.rmtree
  archive_path.rmtree
  checksum_path.rmtree
  package_directory.mkpath
  PACKAGES_PATH.mkpath

  BUILT_APP_PATH.cptree(package_directory + APP_NAME)
  README_PATH.cptree(package_directory + 'README.md')
  GPL_PATH.cptree(package_directory + 'GPL.txt')
  SPARKLE_LICENSE_PATH.cptree(package_directory + 'Sparkle-LICENSE.txt')
  PRERELEASE_NOTICE_PATH.cptree(package_directory + 'DISTRIBUTION-NOTICE.md')

  built_version = IO.popen(
    ['/usr/libexec/PlistBuddy', '-c', 'Print :CFBundleShortVersionString',
     (BUILT_APP_PATH + 'Contents/Info.plist').to_s],
    &:read
  ).strip
  expected_version = version.sub(/-beta\.\d+\z/, '')
  abort "Built version #{built_version} does not match tag version #{expected_version}" unless built_version == expected_version

  sh 'ditto', '-c', '-k', '--sequesterRsrc', '--keepParent',
     package_directory.to_s, archive_path.to_s

  digest = Digest::SHA256.file(archive_path.to_s).hexdigest
  checksum_path.write("#{digest}  #{archive_path.basename}\n")
  puts "Created #{archive_path}"
  puts "Created #{checksum_path}"
end

task :install => [:clean, :build] do |t|
  sh "killall #{APP_SHORT_NAME}" rescue nil
  sh "rm -rf /Applications/#{APP_NAME}"
  sh "sudo mv #{BUILT_APP_PATH} /Applications/"
  sh "open /Applications/#{APP_NAME}"
end

task :package => [:package_app] do |t|
end

task :package_app do |t|
  PACKAGES_PATH.mkpath
  package_path = PACKAGES_PATH + "#{APP_SHORT_NAME}_#{app_version}.tbz"
  package_path.rmtree
  TMP_PATH.rmtree
  TMP_PATH.mkpath
  RELEASE_BUILD_PATH.cptree(TMP_PATH)
  
  doc_path = TMP_PATH + 'doc'
  doc_path.mkpath
  README_PATH.cptree(doc_path)
  GPL_PATH.cptree(doc_path)
  SPARKLE_LICENSE_PATH.cptree(doc_path)
  
  rmglob(TMP_PATH + '**/.DS_Store')
  
  Dir.chdir(TMP_PATH) do
    sh 'tar', 'jcf', package_path.to_s, '.'
  end
  
  TMP_PATH.rmtree
end

desc 'Generate a Sparkle 2 appcast (release infrastructure is deferred to phase 3)'
task :appcast do |t|
  abort 'Sparkle 2 appcast generation requires the phase-3 EdDSA key and HTTPS release feed.'
end

task :web do |t|
  rss_templates = ['rss.rxml']
  html_templates = []
  
  change_log = ''
  version = ''
  pubdate = ''
  
  s = File.open(APPCAST_PATH).read
  if m = %r!<ul>.+?</ul>!m.match(s)
    change_log = m[0]
  end
  if m = %r!sparkle:version="([^"]+)"!m.match(s)
    version = m[1]
  end
  if m = %r!<pubDate>([^<>]+)</pubDate>!m.match(s)
    pubdate = m[1]
  end
  
  time = Time.rfc2822(pubdate)
  date = time.strftime("%Y.%m.%d")
  
  rss_templates.each do |fname|
    template_path = TEMPLATES_PATH + fname
    out_path = WEB_PATH + fname.gsub('.rxml', '.xml')
    
    out_path.rmtree
    e = ERB.new(File.open(template_path).read, nil, '-')
    s = e.result(binding)
    File.open(out_path, 'w') do |f|
      f.write(s)
    end
  end
  
  html_templates.each do |fname|
    template_path = TEMPLATES_PATH + fname
    out_path = WEB_PATH + fname.gsub('.rhtml', '.html')
    
    out_path.rmtree
    e = ERB.new(File.open(template_path).read, nil, '-')
    s = e.result(binding)
    File.open(out_path, 'w') do |f|
      f.write(s)
    end
  end
end


class CommitLog
  attr_accessor :hash, :merge, :author, :date
  attr_reader :lines
  
  def initialize
    @lines = []
  end
  
  def add_line(line)
    @lines << line
  end
  
  def release_version
    ary = @lines.select {|e| e =~ /^released (\d+\.\d+)$/i }
    if ary
      $1
    else
      nil
    end
  end
  
  def one_line
    s = ''
    @lines.each do |e|
      s << e
      s << ' '
    end
    s.chop
  end
  
  def inspect
    "<CommitLog #{hash[0...6]} #{author} #{date}>"
  end
end

def parse_commit_log
  updates = []
  commit = nil
  
  log = `git log | head -n 1000`
  
  log.each_line do |s|
    s.chomp!
    if s =~ /^commit\s+/
      if commit
        updates << commit
      end
      commit = CommitLog.new
      commit.hash = $~.post_match
    elsif s =~ /^Author:\s*/
      commit.author = $~.post_match
    elsif s =~ /^Date:\s*/
      commit.date = $~.post_match
    elsif s =~ /^Merge:\s*/
      commit.merge = $~.post_match
    elsif s =~ /^\s*$/
      ;
    elsif s =~ /^\s+/
      commit.add_line($~.post_match)
    end
  end
  
  updates << commit
  
  ver = app_version
  first = 0
  last = 0
  updates.each_with_index do |e,i|
    rel = e.release_version
    if rel
      if rel == ver
        first = i + 1
      else
        last = i
        break
      end
    end
  end
  
  updates = updates[first...last]
  updates.map {|e| e.one_line }
end

module Util
  def prerelease_version
    version = ENV['VERSION'].to_s.sub(/\Av/, '')
    unless version.match?(/\A\d+\.\d+\.\d+-beta\.\d+\z/)
      abort 'VERSION must use the form v3.0.0-beta.1'
    end
    version
  end

  def version_build_settings
    return [] unless ENV['VERSION']

    version = prerelease_version
    match = version.match(/\A(\d+\.\d+\.\d+)-beta\.(\d+)\z/)
    marketing_version = match[1]
    build_version = "#{marketing_version}.#{match[2]}"
    [
      %(MARKETING_VERSION="#{marketing_version}"),
      %(CURRENT_PROJECT_VERSION="#{build_version}"),
    ]
  end

  def app_version
    info_plist = BUILT_APP_PATH + 'Contents/Info.plist'
    if info_plist.file?
      value = IO.popen(
        ['/usr/libexec/PlistBuddy', '-c', 'Print :CFBundleShortVersionString', info_plist.to_s],
        &:read
      ).strip
      return value unless value.empty?
    end

    project = (ROOT_PATH + "#{APP_SHORT_NAME}.xcodeproj/project.pbxproj").read
    match = project.match(/MARKETING_VERSION = ([^;]+);/)
    match && match[1]
  end
  
  def rmglob(path)
    FileUtils.rm_rf(Dir.glob(path.to_s))
  end
end
include Util

class Pathname
  def rmtree
    FileUtils.rm_rf(to_s)
  end
  
  def cptree(to)
    FileUtils.cp_r(to_s, to.to_s)
  end
end
