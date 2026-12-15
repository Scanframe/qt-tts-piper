cmake_minimum_required(VERSION 3.29...4.4)

if (SfPiperLib_FOUND)
	return()
endif ()

# FetchContent added in CMake 3.11, downloads during the configure step.
include(FetchContent)

# Function to create isolating scope for global variables having effect on tha call to FetchContent_MakeAvailable().
function(_piper_fetch_amd_make_available_)
	# Make repository only build the piper library and ignore the Python part.
	set(PIPER_BUILD_LIB_ONLY ON)
	# Ignore install rules.
	set(CMAKE_SKIP_INSTALL_RULES TRUE)
	# Force PIC compilation for the Piper library.
	set(CMAKE_POSITION_INDEPENDENT_CODE ON)
	# Set the output for the piper dynamic library.
	set(CMAKE_LIBRARY_OUTPUT_DIRECTORY "${CMAKE_LIBRARY_OUTPUT_DIRECTORY}/texttospeech")
	# Make the call to fetch Piper.
	FetchContent_MakeAvailable(${ARGN})
endfunction()

# Bailout when the target is already defined.
if (TARGET "espeak-ng-data")
	# Already defined. Verify if the version is the same.
	if (SfEspeakNgData_FIND_VERSION VERSION_EQUAL SfEspeakNgData_VERSION)
		return()
	endif ()
	message(SEND_ERROR
		"Already loaded version ${SfEspeakNgData_VERSION} "
		"but version ${PACKAGE_FIND_VERSION} was requested.")
endif ()

# Import piper1-gpl library.
FetchContent_Declare(
	"piper-${SfPiperLib_VERSION}"
	URL "https://github.com/scanframe-org/piper1-gpl/archive/refs/tags/${SfPiperLib_VERSION}.tar.gz"
	DOWNLOAD_EXTRACT_TIMESTAMP TRUE
	EXCLUDE_FROM_ALL
)

_piper_fetch_amd_make_available_("piper-${SfPiperLib_VERSION}")

#===========================================================================

# Location of the piper models.
set(SF_PIPER_MODELS_DIR "${CMAKE_LIBRARY_OUTPUT_DIRECTORY}/texttospeech/models" CACHE STRING INTERNAL)

# Downloads Piper voice model files using models.py.
#
# Downloads the .onnx and .onnx.json files for one voice into MODELS_DIR
# (defaults to SF_PIPER_MODELS_DIR).  Already-present files are skipped.
#
# Signatures:
#   Sf_DownloadPiperModels(DEFAULT [MODELS_DIR <dir>])
#   Sf_DownloadPiperModels(
#       LANGUAGE <lang>    # e.g. "en"
#       REGION   <region>  # e.g. "US"
#       DATASET  <dataset> # e.g. "hfc_female"
#       QUALITY  <quality> # e.g. "medium"
#       [MODELS_DIR <dir>]
#   )
function(Sf_PiperDownloadModels)
	cmake_parse_arguments(_arg "DEFAULT" "LANGUAGE;REGION;DATASET;QUALITY;MODELS_DIR" "" ${ARGN})
	find_package(Python3 REQUIRED COMPONENTS Interpreter)
	# models.py lives one level above the cmake/ directory (i.e. the project root).
	set(_script "${CMAKE_CURRENT_LIST_DIR}/models.py")
	if (NOT EXISTS "${_script}")
		message(FATAL_ERROR "${CMAKE_CURRENT_FUNCTION}: models.py not found at '${_script}'.")
	endif ()
	if (NOT _arg_MODELS_DIR)
		set(_arg_MODELS_DIR "${SF_PIPER_MODELS_DIR}")
	endif ()
	set(_cmd "${Python3_EXECUTABLE}" "${_script}" --models-directory "${_arg_MODELS_DIR}")

	if (_arg_DEFAULT)
		list(APPEND _cmd --default)
	else ()
		foreach (_required LANGUAGE REGION DATASET QUALITY)
			if (NOT _arg_${_required})
				message(FATAL_ERROR
					"${CMAKE_CURRENT_FUNCTION}: ${_required} is required "
					"(or use DEFAULT to download the built-in voice list).")
			endif ()
		endforeach ()
		list(APPEND _cmd
			--language "${_arg_LANGUAGE}"
			--region   "${_arg_REGION}"
			--dataset  "${_arg_DATASET}"
			--quality  "${_arg_QUALITY}")
	endif ()

	message(STATUS "${CMAKE_CURRENT_FUNCTION}: running models.py ...")
	execute_process(
		COMMAND         ${_cmd}
		RESULT_VARIABLE _result
		OUTPUT_VARIABLE _output
		ERROR_VARIABLE  _error
		OUTPUT_STRIP_TRAILING_WHITESPACE
		ERROR_STRIP_TRAILING_WHITESPACE
	)
	if (_output)
		message(STATUS "${_output}")
	endif ()
	if (_result)
		message(WARNING "${CMAKE_CURRENT_FUNCTION}: models.py exited with code ${_result}.\n${_error}")
	endif ()
endfunction()

function(Sf_PiperInstallOnnxRuntime)
	# Check if the library file exists and fail when it does not.
	if (NOT EXISTS "${ONNXRUNTIME_LIB}")
		message(SEND_ERROR "No onnxruntime library found in variable 'ONNXRUNTIME_LIB'!")
	endif ()
	# For Windows builds the import library is to be replaced with the DLL extension to get the actual file to copy.
	if (WIN32)
		cmake_path(REPLACE_EXTENSION ONNXRUNTIME_LIB "")
		file(GLOB _files RELATIVE "${CMAKE_BINARY_DIR}" "${ONNXRUNTIME_LIB}.*")
		# Only keep the DLL's in a case insensitive way.
		list(FILTER _files INCLUDE REGEX "\\.[dD][lL][lL]$")
	else ()
		cmake_path(REPLACE_EXTENSION ONNXRUNTIME_LIB "")
		file(GLOB _files RELATIVE "${CMAKE_BINARY_DIR}" "${ONNXRUNTIME_LIB}.*")
	endif ()
	# On Linux it is a file accompanied by symbolic links and a wildcard is used.
	set(_trg_dir "${CMAKE_LIBRARY_OUTPUT_DIRECTORY}/texttospeech")
	set(_install_dir "lib/texttospeech/")
	# Windows 11 need onnxruntime library next to the runtime-directory since it has an older version present.
	if (WIN32)
		set(_trg_dir "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}")
		set(_install_dir ".")
	endif ()
	# Prevent copying.
	foreach (_file IN LISTS _files)
		if (NOT EXISTS "${_trg_dir}/${_file}")
			message(STATUS "PiperLib copying: ${_file}")
			file(COPY "${CMAKE_BINARY_DIR}/${_file}" DESTINATION "${_trg_dir}")
		endif ()
		install(FILES "${CMAKE_BINARY_DIR}/${_file}" DESTINATION "${_install_dir}" COMPONENT "${SF_DEFAULT_COMPONENT_NAME}")
	endforeach ()
endfunction()



