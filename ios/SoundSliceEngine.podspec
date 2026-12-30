Pod::Spec.new do |s|
  s.name             = 'SoundSliceEngine'
  s.version          = '0.1.0'
  s.summary          = 'Shared C++ audio engine for SoundSlice (Core Audio / JUCE 8 ready).'
  s.homepage         = 'https://soundslice.local'
  s.license          = { :type => 'Proprietary' }
  s.author           = { 'SoundSlice Team' => 'dev@soundslice.local' }
  s.source           = { :path => '.' }
  s.platform         = :ios, '16.0'
  s.swift_version    = '5.0'

  s.source_files = [
    '../native/engine/include/soundslice/*.{h,hpp}',
    '../native/engine/src/*.cpp',
    '../native/engine/src/dsp/*.cpp',
    '../native/engine/src/io/*.cpp'
  ]
  s.public_header_files = '../native/engine/include/soundslice/soundslice_engine.h'
  s.header_mappings_dir = '../native/engine/include'

  s.pod_target_xcconfig = {
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
    'CLANG_CXX_LIBRARY' => 'libc++',
    'HEADER_SEARCH_PATHS' => '"$(PODS_TARGET_SRCROOT)/../native/engine/include"',
    'OTHER_LDFLAGS' => '-Wl,-export_dynamic'
  }
  s.libraries = 'c++'
  s.frameworks = 'AVFoundation', 'AudioToolbox', 'CoreAudio'
end
