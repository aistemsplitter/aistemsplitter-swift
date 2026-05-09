Pod::Spec.new do |s|
  s.name = 'AIStemSplitter'
  s.version = '0.1.0'
  s.summary = 'Official Swift SDK for the AIStemSplitter public API.'
  s.description = 'AIStemSplitter provides typed Swift access to credits, uploads, split creation, split status polling, and API error handling for https://aistemsplitter.org/developers/api.'
  s.homepage = 'https://aistemsplitter.org'
  s.license = { type: 'MIT', file: 'LICENSE' }
  s.author = { 'AIStemSplitter' => 'support@aistemsplitter.org' }
  s.source = { git: 'https://github.com/aistemsplitter/aistemsplitter-swift.git', tag: s.version.to_s }
  s.documentation_url = 'https://aistemsplitter.org/developers/api'
  s.swift_versions = ['5.10']
  s.ios.deployment_target = '15.0'
  s.osx.deployment_target = '12.0'
  s.source_files = 'Sources/AIStemSplitter/**/*.swift'
end
