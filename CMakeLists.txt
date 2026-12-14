# Required first entry checking the cmake version.
cmake_minimum_required(VERSION 3.29...4.4)

# Make it so our own packages are found and also the ones in the sub-module library.
list(APPEND CMAKE_PREFIX_PATH "${CMAKE_CURRENT_LIST_DIR}/cmake" "${CMAKE_CURRENT_LIST_DIR}/cmake/lib")

# Package needed for Sf_GetGitTagVersion().
find_package(SfBase CONFIG REQUIRED)
# Package setting the correct tool chain according the host and SF_COMPILER.
find_package(SfToolChain CONFIG REQUIRED)

# Get the Git versions from the repository of this files directory.
Sf_GetGitTagVersion(_Versions "${CMAKE_CURRENT_LIST_DIR}")

# Report the found Git tag found version.
Sf_ReportGitTagVersion("${_Versions}")
# Split the list into separate values.
list(GET _Versions 0 SF_GIT_TAG_VERSION)
list(GET _Versions 1 SF_GIT_TAG_RC)
list(GET _Versions 2 SF_GIT_TAG_COMMITS)
# Convert the versions list to a string.
Sf_VersionToString(SF_VERSION "${_Versions}")


set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreadedDLL")

# Set the global project name.
project("qt-tts-piper"
	VERSION "${SF_GIT_TAG_VERSION}"
	DESCRIPTION "Piper1GPL Text to Speech Qt6 Plugin"
	HOMEPAGE_URL "https://git.scanframe.com/shared/qt-tts-piper"
	LANGUAGES C CXX
)

# Check if the cmake is available and include it to maybe overrule CMakePresets.json cache variables.
if (EXISTS "${CMAKE_CURRENT_LIST_DIR}/user.cmake")
	include("${CMAKE_CURRENT_LIST_DIR}/user.cmake")
endif ()

##
## Fix for the ONNX Runtime download since the one in the Piper cmake config is gone from GitHub.
## Newer version like Piper 1.8.0 are relying on the ONNX Runtime from Nuget.
## Here another location (https://dl.photoprism.app/onnx/runtime/) overriding the default from the piper configuration.
##
set(ONNXRUNTIME_URL "" CACHE STRING "URL to download the ONNX Runtime from.")
set(ONNXRUNTIME_URL "https://dl.photoprism.app/onnx/runtime/v${ONNXRUNTIME_VERSION}/onnxruntime-")
if (CMAKE_SYSTEM_NAME STREQUAL "Linux")
	if (SF_ARCHITECTURE STREQUAL "x86_64")
		string(APPEND ONNXRUNTIME_URL "linux-x64-${ONNXRUNTIME_VERSION}.tgz")
	elseif (SF_ARCHITECTURE STREQUAL "aarch64")
		string(APPEND ONNXRUNTIME_URL "linux-aarch64-${ONNXRUNTIME_VERSION}.tgz")
	else ()
		message(SEND_ERROR "Unsupported architecture: ${SF_ARCHITECTURE}")
	endif ()
elseif (CMAKE_SYSTEM_NAME STREQUAL "Windows")
	if (SF_ARCHITECTURE STREQUAL "x86_64")
		string(APPEND ONNXRUNTIME_URL "win-x64-${ONNXRUNTIME_VERSION}.zip")
	elseif (SF_ARCHITECTURE STREQUAL "aarch64")
		string(APPEND ONNXRUNTIME_URL "win-arm64-${ONNXRUNTIME_VERSION}.zip")
	else ()
		message(SEND_ERROR "Unsupported architecture: ${SF_ARCHITECTURE}")
	endif ()
else ()
	message(SEND_ERROR "Unsupported platform: ${CMAKE_SYSTEM_NAME}")
endif ()

# Add top target for displaying info on the compiled target where Sf_AddExifTarget() is called on.
add_custom_target("exif" ALL)

# Use faster linker for Windows maybe?
if (WIN32)
	# Adding option '-mwindows' as a linker flag will remove the console.
	set(CMAKE_EXE_LINKER_FLAGS "${CMAKE_EXE_LINKER_FLAGS} -fuse-ld=bfd")
	# Prevent error when configuring for cross compile for Windows in Linux.
	if (CMAKE_HOST_SYSTEM_NAME STREQUAL "Linux")
		# Make some cmake files happy so they do report "Not found".
		set(Vulkan_INCLUDE_DIR "/tmp")
	endif ()
	# Needed to be able to set debug breaks using MSVC
	set(CMAKE_C_FLAGS_DEBUG "${CMAKE_C_FLAGS_DEBUG} -D_DEBUG")
	# When using the release runtime library, the QT_NO_DEBUG must be defined
	# to prevent the "Cannot mix debug and release libraries" error when loading plugins.
	if (CMAKE_MSVC_RUNTIME_LIBRARY MATCHES "DLL$|Static$")
		add_compile_definitions(QT_NO_DEBUG)
	endif ()
endif ()

# Add the message log context for debug builds so %{function}, %{file} and %{line} are available in the log.
# It can be specified by environment variable:
#   QT_MESSAGE_PATTERN="%{if-category}%{category}: %{endif}%{function}: %{message}"
# And not to forget by categorized log entry and rules:
#   QT_LOGGING_RULES=qt.tts.*=true
if (CMAKE_BUILD_TYPE STREQUAL "Debug")
	add_compile_definitions(QT_MESSAGELOGCONTEXT)
endif()

# Make sure builds do not wind up in the source directory.
find_package(SfBuildCheck CONFIG REQUIRED)
# When QT is required for building.
if (SF_BUILD_QT)
	# Get the Qt version from the 'SF_QT_VERSION' environment variable if possible.
	Sf_ReadEnvironmentValue(_Version "SF_QT_VERSION")
	# When not use the ini-file.
	if (NOT _Version)
		# Get the Qt version from the 'build.ini' file or the ENVVAR 'SF_QT_VERSION' or finally the passed default.
		Sf_ReadIniValue(_Version "${CMAKE_CURRENT_LIST_DIR}/build.ini" "config" "qt-ver")
	endif ()
	# Install/fetch the Qt Libraries.
	find_package(SfQtLibrary "${_Version}" CONFIG REQUIRED)
endif ()

# Set the C++ standard to 20 even when Qt6 framework is build using C++17.
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_C_STANDARD 17)

# Show all information on the current toolchain and system and host.
Sf_ToolChainInfo()

if (SF_BUILD_TESTING)
	# Pin the version for the SfCatch2 package other then the default.
	Sf_ReadIniValue(_Version "${CMAKE_CURRENT_LIST_DIR}/build.ini" "config" "catch2-ver" DEFAULT "3.12.0")
	find_package(SfCatch2 "${_Version}" CONFIG)
	# Prevents Catch2 from adding targets.
	set_property(GLOBAL PROPERTY CTEST_TARGETS_ADDED 1)
	# Enable the tests added with add_test.
	enable_testing()
	# Include CDash dashboard testing module and it sets the BUILD_TESTING to 'ON'.
	include(CTest)
endif ()

# Satisfy cmake to prevent warning.
if (CMAKE_VERBOSE_MAKEFILE)
	message(STATUS "Verbosity enabled.")
endif ()

# Add Sub Projects in the right order of dependencies.
add_subdirectory(src)

if (SF_BUILD_TESTING)
	Sf_DownloadPiperModels(DEFAULT)
endif ()

# Windows 11 need onnxruntime library next to the executable since itself has an older version present.
if (WIN32)
	file(GLOB _Files "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/onnxruntime.*")
else ()
	file(GLOB _Files "${CMAKE_LIBRARY_OUTPUT_DIRECTORY}/texttospeech/libonnxruntime.*")
endif ()
list(LENGTH _Files _FilesLength)
if (_FilesLength EQUAL 0)
	message(SEND_ERROR "Need onnxruntime library to be present in the build directory.")
else ()
	if (WIN32)
		install(FILES ${_Files} DESTINATION "." COMPONENT "${SF_DEFAULT_COMPONENT_NAME}")
	else ()
		install(FILES ${_Files} DESTINATION "lib/texttospeech/" COMPONENT "${SF_DEFAULT_COMPONENT_NAME}")
	endif ()
endif ()
# Common models directory for any build.
set(_ModelsDir "${CMAKE_CURRENT_LIST_DIR}/bin/models")
# Get the real path of the models directory since it is a symlink (development only to save space).
if (NOT EXISTS "${_ModelsDir}")
	get_filename_component(_ModelsDir "${CMAKE_LIBRARY_OUTPUT_DIRECTORY}/texttospeech/models" REALPATH)
endif ()
# Install the models files.
install(DIRECTORY "${_ModelsDir}" DESTINATION "lib/texttospeech" COMPONENT "${SF_DEFAULT_COMPONENT_NAME}")
# Install the espeak-ng data files.
install(DIRECTORY "${CMAKE_LIBRARY_OUTPUT_DIRECTORY}/texttospeech/espeak-ng-data"
	DESTINATION "lib/texttospeech" COMPONENT "${SF_DEFAULT_COMPONENT_NAME}")
# Install the TTS plugin.
install(TARGETS "sf-tts-piper"
	# Windows uses the runtime destination to install the plugin.
	# Linux uses the library destination to install the plugin.
	# The plugin is installed in the 'lib/texttospeech' directory.
	RUNTIME DESTINATION "lib/texttospeech" COMPONENT "${SF_DEFAULT_COMPONENT_NAME}"
	LIBRARY DESTINATION "lib/texttospeech" COMPONENT "${SF_DEFAULT_COMPONENT_NAME}"
)

# Set the 'RUNPATH' for all targets and report each target's values.
sf_SetRunPath(REPORT)

# Add Doxygen document project when this is the top level project.
if (PROJECT_IS_TOP_LEVEL)
	# Include Markdown files recursively except for the root of the project.
	set(_md_includes "*.md" "doc/*.md" "docs/*.md" "cmake/lib/tpl/root/AGENTS.md" "cmake/lib/doc/*.md" "src/*.md")
	# Add doxygen project when SfDoxygen was found.
	find_package(SfDoxygen 1.16.1 CONFIG QUIET)
	if (SfDoxygen_FOUND)
		Sf_AddDoxygenDocument("document" THEME INCLUDE ${_md_includes} LOGO "doc/logo.png" MAIN "*")
	endif ()
endif ()

# Add package build config when not building coverage.
if (CMAKE_BUILD_TYPE STREQUAL "Coverage")
	Sf_AddTestCoverageReport()
else ()
	if (EXISTS "${SF_CPACK_PREPARE_FILE}")
		include("${SF_CPACK_PREPARE_FILE}")
	endif ()
endif ()
