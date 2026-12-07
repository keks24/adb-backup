#!/bin/bash
############################################################################
# Copyright 2025-2026 Ramon Fischer                                        #
#                                                                          #
# Licensed under the Apache License, Version 2.0 (the "License");          #
# you may not use this file except in compliance with the License.         #
# You may obtain a copy of the License at                                  #
#                                                                          #
#     http://www.apache.org/licenses/LICENSE-2.0                           #
#                                                                          #
# Unless required by applicable law or agreed to in writing, software      #
# distributed under the License is distributed on an "AS IS" BASIS,        #
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. #
# See the License for the specific language governing permissions and      #
# limitations under the License.                                           #
############################################################################

# exit immediately on pipe errors
set -o pipefail

# be able to kill the script gracefully within functions
## on "SIGTERM" signal, execute "exit 1"
trap "exit 1" SIGTERM

# define global variables
script_directory_path="${0%/*}"
script_name="${0##*/}"
## make script pid available; also for subshells ("export")
export SCRIPT_PID="${$}"
configuration_name="${script_name%.sh}.conf"
configuration_file="${script_directory_path}/${configuration_name}"
source "${configuration_file}"

# secure access permissions
## created files: 600
## created directories: 700
umask 0077

createBackupDirectories()
{
    declare -a subdirectory_array
    local subdirectory
    local array_element

    /bin/mkdir \
        --parent \
        "${backup_directory}" \
        "${backup_directory}/${block_device_directory}"

    subdirectory_array=(
                        $(
                            for array_element in \
                                "${system_information_array[@]}" \
                                "${decrypted_files_array[@]}"
                            do
                                # remove everything after the last slash
                                # character.
                                # example: "/proc/blkid.tab" to "/proc"
                                echo "${array_element%/*}"
                            done | /bin/sort --unique
                         )
                       )

    for subdirectory in "${subdirectory_array[@]}"
    do
        /bin/mkdir --parent "${backup_directory}/${subdirectory}"
    done
}

createBackupDirectories

createLogFiles()
{
    declare -a log_file_array
    log_file_array=(
                    "${log_file}"
                    "${error_log_file}"
                   )

    /bin/touch "${log_file_array[@]}"
}

createLogFiles

declare -a command_array
command_array=(
                "/bin/mkdir"
                "/bin/sleep"
                "/bin/sort"
                "/bin/touch"
                "/usr/bin/adb"
                "/usr/bin/b2sum"
                "/usr/bin/gawk"
                "/usr/bin/id"
                "/usr/bin/nproc"
                "/usr/bin/pixz"
                "/usr/bin/tee"
                "/usr/bin/xargs"
                "/usr/bin/xz"
              )
checkCommands()
{
    local current_command

    unalias "${command_array[@]##*/}" 2>/dev/null || true

    {
        for current_command in "${command_array[@]}"
        do
            if ! command -v "${current_command}" >/dev/null
            then
                echo -e "\e[01;31mCould not find command '${current_command}'.\e[0m" >&2
                kill -s SIGTERM "${SCRIPT_PID}"
            fi
        done
    # needs to be done manually, due to function dependency conflicts.
    } > >(/usr/bin/tee --append "${log_file}" >&1) 2> >(/usr/bin/tee --append "${error_log_file}" >&2)
}

checkCommands

# define more global variables
## "checkCommands" must be executed before this!
effective_username=$(/usr/bin/id --user --name)
available_processors=$(/usr/bin/nproc --all --ignore="${ignore_processor_count}")

# global functions
outputWarningError()
{
    # every output of this function should be redirected to "stderr"!
    # the script should be terminated after calling this function!

    local caller_function_name="${FUNCNAME[1]}"
    local message="${1}"
    local message_type="${2}"

    case "${message_type}" in
        "warning")
            {
                echo -e "${date_time_format@P}: \e[01;33m${adb_device_id}: [${caller_function_name}]: ${message}\e[0m" >&2
                # wait 1 ms for an ordered output, otherwise subshells may be
                # executed in parallel.
                /bin/sleep 0.001s
            } 2> >(writeLogFile "error")
            ;;

        "error")
            {
                echo -e "${date_time_format@P}: \e[01;31m${adb_device_id}: [${caller_function_name}]: ${message}\e[0m" >&2
                # wait 1 ms for an ordered output, otherwise subshells may be
                # executed in parallel.
                /bin/sleep 0.001s
            } 2> >(writeLogFile "error")
            ;;

        *)
            {
                # no coloured output
                echo -e "${date_time_format@P}: ${adb_device_id}: ${message}" >&2
            } 2> >(writeLogFile "error")
    esac
}

writeLogFile()
{
    local log_type="${1}"

    case "${log_type}" in
        "log")
            if [[ -O "${log_file}" && -r "${log_file}" && -w "${log_file}" ]]
            then
                # redirect to "log file" and to "stdout"
                /usr/bin/tee --append "${log_file}" >&1
            else
                outputWarningError "The log file: '${log_file}' is either not owned by effective user '${effective_username}', has no 'read' or 'write' permissions." "error"
                kill -s SIGTERM "${SCRIPT_PID}"
            fi
            ;;

        "error")
            if [[ -O "${log_file}" && -r "${log_file}" && -w "${log_file}" ]]
            then
                # redirect to "error log file" and to "stderr"
                /usr/bin/tee --append "${error_log_file}" >&2
            else
                outputWarningError "The error log file: '${log_file}' is either not owned by effective user '${effective_username}', has no 'read' or 'write' permissions." "error"
                kill -s SIGTERM "${SCRIPT_PID}"
            fi
            ;;

        *)
            outputWarningError "Wrong argument '${log_type}': Must be either 'log' or 'error'." "error"
            kill -s SIGTERM "${SCRIPT_PID}"
    esac
}


outputNewline()
{
    {
        echo -e "${date_time_format@P}: \e[01;34m${adb_device_id}:\e[0m"
        # wait 1 ms for an ordered output, otherwise subshells may be
        # executed in parallel.
        /bin/sleep 0.001s
    } > >(writeLogFile "log") 2> >(writeLogFile "error")
}

outputCurrentStep()
{
    # every output of this function should be redirected to "stdout"!
    # the script should continue after calling this function!

    local message="${1}"
    local message_type="${2}"

    case "${message_type}" in
        "normal")
            {
                echo -e "${date_time_format@P}: \e[01;34m${adb_device_id}: ${message}\e[0m"
            } > >(writeLogFile "log")
        ;;

        "warning")
            {
                echo -e "${date_time_format@P}: \e[01;33m${adb_device_id}: ${message}\e[0m"
            } > >(writeLogFile "log")
        ;;

        *)
            outputWarningError "Wrong argument '${message_type}': Must be either 'normal' or 'warning'." "error"
            kill -s SIGTERM "${SCRIPT_PID}"
    esac
}

# TODO: call "getPartitionList" once and save as global variable.
getPartitionList()
{
    local partition_file="${backup_directory}/${partition_table_file}"
    local partition_table
    local partition_name_list

    if [[ -f "${partition_file}" ]]
    then
        # get partition information from file
        partition_table=$(< "${partition_file}")
        # filter list of partition names
        partition_name_list=$(
                                /usr/bin/gawk \
                                    --assign="partition_regex=${partition_regex}" \
                                    '$0 ~ partition_regex { print $4 }' <<< "${partition_table}"
                             )
        echo "${partition_name_list}"
    else
        outputWarningError "Could not find file: '${partition_file}'" "error"
        kill -s SIGTERM "${SCRIPT_PID}"
    fi
}

executeArchiveCommand()
{
    local image_file="${1}"

    {
        /usr/bin/pixz -9 "${image_file}"
    } > >(writeLogFile "log") 2> >(writeLogFile "error")
}

executeArchiveVerifyCommand()
{
    declare -a compressed_image_file_array
    # TODO: handle spaces or special characters in file or directory names
    compressed_image_file_array=("${@}")

    {
        # terminate each array element by a null-byte character
        printf "%s\0" "${compressed_image_file_array[@]}" \
            | /usr/bin/xargs \
                --null \
                --no-run-if-empty \
                --max-procs="${available_processors}" \
                --max-args="${xargs_max_args}" \
                /usr/bin/xz --test
    } > >(writeLogFile "log") 2> >(writeLogFile "error")
}

executeChecksumCommand()
{
    declare -a compressed_image_file_array
    # TODO: handle spaces or special characters in file or directory names
    compressed_image_file_array=("${@}")

    {
        # terminate each array element by a null-byte character
        printf "%s\0" "${compressed_image_file_array[@]}" \
            | /usr/bin/xargs \
                --null \
                --no-run-if-empty \
                --max-procs="${available_processors}" \
                --replace="{}" \
                /bin/bash -c \
                    "/usr/bin/b2sum '{}' > '{}.b2'"
    } > >(writeLogFile "log") 2> >(writeLogFile "error")
}

executeChecksumVerifyCommand()
{
    declare -a checksum_file_array
    # TODO: handle spaces or special characters in file or directory names
    checksum_file_array=("${@}")

    {
        # terminate each array element by a null-byte character
        printf "%s\0" "${checksum_file_array[@]}" \
            | /usr/bin/xargs \
                --null \
                --no-run-if-empty \
                --max-procs="${available_processors}" \
                --max-args="${xargs_max_args}" \
                /usr/bin/b2sum --check --quiet
    } > >(writeLogFile "log") 2> >(writeLogFile "error")
}

executeAdbCommand()
{
    # mandatory
    local device_id="${1}"
    local command_type="${2}"
    local first_parameter="${3}"
    # optional
    local second_parameter="${4}"
    local third_parameter="${5}"

    {
        # TODO: let "adb" exit on error immediately.
        /usr/bin/adb \
            -s "${device_id}" \
            "${command_type}" \
            "${first_parameter}" \
            "${second_parameter}" \
            "${third_parameter}"
    # redirect the adb's progress output ("stderr") to "stdout".
    # this will also cause error messages to be written to the "stdout"
    # log file.
    } > >(writeLogFile "log") 2>&1
}

deviceFileDirectoryExists()
{
    local device_file="${1}"

    if executeAdbCommand "${adb_device_id}" "shell" "test -e '${device_file}'" >/dev/null
    then
        # exists
        return 0
    else
        # does not exist
        return 1
    fi
}

checkDeviceConnection()
{
    local boot_mode="${1}"
    local no_output="${2}"
    local device_regex="${adb_device_id} +?${boot_mode} ${transport_protocol}.*?${product_name} ${model_name} ${device_name}.*?$"
    # "adb server" will be started here, if there is no "adb process".
    local adb_command_output=$(/usr/bin/adb devices -l)

    if ! /usr/bin/gawk \
            --assign="device_regex=${device_regex}" \
            'BEGIN{
                match_found=0;
            }

            {
                adb_command_output=$0;

                if(adb_command_output ~ device_regex)
                    match_found=1;
            }

            END{
                if(match_found)
                    # return true
                    exit 0;

                else
                    # return false
                    exit 1;
            }' <<< "${adb_command_output}"
    then
        # TODO: is there a better solution, than this?
        if [[ "${no_output}" == "disable_output" ]]
        then
            return 1
        else
            outputWarningError "The 'ADB device ID' must be: '${adb_device_id}'." "error"
            outputWarningError "The 'transport protocol' must be: '${transport_protocol}'." "error"
            outputWarningError "The 'product name' must be: '${product_name}'." "error"
            outputWarningError "The 'boot mode' must be: '${boot_mode}'." "error"
            outputWarningError "The 'device name' must be: '${device_name}'." "error"
            outputWarningError "The 'model name' must be: '${model_name}'." "error"
            outputWarningError "" "error"
            outputWarningError "ADB command output (\"/usr/bin/adb devices -l\"):" "warning"
            outputWarningError "${adb_command_output}" ""
            outputWarningError "" "warning"
            outputWarningError "\e[01;33mMake sure to reboot the device to '${boot_mode} mode', in order to create a clean backup of all partitions: '/usr/bin/adb reboot ${boot_mode}'\e[0m" "warning"
            kill -s SIGTERM "${SCRIPT_PID}"
        fi
    fi
}

saveSystemInformation()
{
    local current_boot_mode="${1}"
    local device_file
    local decrypted_device_file

    case "${current_boot_mode}" in
        "device")
            for decrypted_device_file in "${decrypted_files_array[@]}"
            do
                if deviceFileDirectoryExists "${decrypted_device_file}"
                then
                    outputCurrentStep "Saving file or directory: '${decrypted_device_file}' to '${backup_directory}/${decrypted_device_file}'..." "normal"
                    executeAdbCommand "${adb_device_id}" "pull" "-a" "${decrypted_device_file}" "${backup_directory}/${decrypted_device_file}"
                else
                    outputWarningError "Could not find file or directory on device: '${decrypted_device_file}'." "error"
                    kill -s SIGTERM "${SCRIPT_PID}"
                fi
                outputNewline
            done
            ;;

        "recovery")
            if [[ "${system_information_array[@]}" == *"/proc/partitions"* ]]
            then
                for device_file in "${system_information_array[@]}"
                do
                    if deviceFileDirectoryExists "${device_file}"
                    then
                        outputCurrentStep "Saving file or directory: '${device_file}' to '${backup_directory}/${device_file}'..." "normal"
                        executeAdbCommand "${adb_device_id}" "pull" "-a" "${device_file}" "${backup_directory}/${device_file}"
                    else
                        outputWarningError "Could not find file on device: '${device_file}'." "error"
                        kill -s SIGTERM "${SCRIPT_PID}"
                    fi
                done
            else
                outputWarningError "Saving the file: '/proc/partitions' is mandatory!" "error"
                kill -s SIGTERM "${SCRIPT_PID}"
            fi

            outputCurrentStep "Saving partition labels: from '${partition_label_directory}' to '${partition_label_file}'..." "normal"
            if deviceFileDirectoryExists "${partition_label_directory}"
            then
                executeAdbCommand "${adb_device_id}" "shell" "ls -l '${partition_label_directory}'" > "${partition_label_file}"
            else
                outputWarningError "Could not find directory on device: '${partition_label_directory}'." "error"
                kill -s SIGTERM "${SCRIPT_PID}"
            fi
            outputNewline
            ;;

        *)
            outputWarningError "Wrong argument '${current_boot_mode}': Must be either 'device' or 'recovery'." "error"
            kill -s SIGTERM "${SCRIPT_PID}"

    esac
}

rebootDevice()
{
    local target_boot_mode="${1}"

    case "${target_boot_mode}" in
        "recovery")
            outputCurrentStep "Rebooting device to: '${target_boot_mode} mode'..." "warning"

            executeAdbCommand "${adb_device_id}" "reboot" "${target_boot_mode}"

            outputCurrentStep "" "warning"

            outputCurrentStep "Waiting for device to boot to: '${target_boot_mode} mode'. Please enable 'ADB'..." "warning"

            # check, if device is booted in target boot mode
            while ! checkDeviceConnection "recovery" "disable_output"
            do
                /bin/sleep 2s
            done

            outputCurrentStep "" "warning"
            ;;

        "device")
            outputCurrentStep "Rebooting device to: '${target_boot_mode} mode'..." "warning"

            executeAdbCommand "${adb_device_id}" "reboot" "${target_boot_mode}"

            outputCurrentStep "" "warning"
            ;;

        *)
            outputWarningError "Wrong argument '${target_boot_mode}': Must be 'recovery' or 'device'." "error"
            kill -s SIGTERM "${SCRIPT_PID}"
    esac
}

savePartitionsAsImages()
{
    # TODO: call "getPartitionList" once and save as global variable.
    local partition_name_list=$(getPartitionList)
    local partition_name
    local device_partition_file
    local image_file

    # save partitions as image files
    while read -r partition_name
    do
        device_partition_file="${block_device_directory}/${partition_name}"
        image_file="${backup_directory}/${block_device_directory}/${partition_name}.img"

        outputCurrentStep "Saving block device file: '${device_partition_file}' to '${image_file}'..." "normal"
        # "adb pull" is much faster than "adb shell 'cat [...]'"
        executeAdbCommand "${adb_device_id}" "pull" "-a" "${device_partition_file}" "${image_file}"
    done <<< "${partition_name_list}"

    outputNewline
    outputCurrentStep "The Android device can now be safely disconnected..." "warning"
    outputCurrentStep "" "warning"
}

archiveImages()
{
    # TODO: call "getPartitionList" once and save as global variable.
    local partition_name_list=$(getPartitionList)
    local partition_name
    local image_file
    local compressed_image_file

    while read -r partition_name
    do
        image_file="${backup_directory}/${block_device_directory}/${partition_name}.img"
        compressed_image_file="${image_file}.xz"

        outputCurrentStep "Compressing image file: '${image_file}' to '${compressed_image_file}'..." "normal"
        executeArchiveCommand "${image_file}"
    done <<< "${partition_name_list}"

    outputNewline
}

verifyArchiveIntegrity()
{
    # TODO: call "getPartitionList" once and save as global variable.
    local partition_name_list=$(getPartitionList)
    local partition_name
    local image_file
    declare -a compressed_image_file_array

    while read -r partition_name
    do
        image_file="${backup_directory}/${block_device_directory}/${partition_name}.img"
        compressed_image_file_array+=("${image_file}.xz")
    done <<< "${partition_name_list}"

    outputCurrentStep "Verifying archive integrity of: '${compressed_image_file_array[*]}'..." "normal"
    executeArchiveVerifyCommand "${compressed_image_file_array[@]}"
    outputNewline
}

generateChecksums()
{
    # TODO: call "getPartitionList" once and save as global variable.
    local partition_name_list=$(getPartitionList)
    local partition_name
    local image_file
    declare -a  compressed_image_file_array
    declare -a checksum_file_array

    while read -r partition_name
    do
        image_file="${backup_directory}/${block_device_directory}/${partition_name}.img"
        compressed_image_file_array+=("${image_file}.xz")
        checksum_file_array+=("${image_file}.xz.b2")
    done <<< "${partition_name_list}"

    outputCurrentStep "Generating BLAKE2 checksum files: '${checksum_file_array[*]}'..." "normal"
    executeChecksumCommand "${compressed_image_file_array[@]}"
    outputNewline
}

verifyArchiveChecksums()
{
    # TODO: call "getPartitionList" once and save as global variable.
    local partition_name_list=$(getPartitionList)
    local partition_name
    local image_file
    local compressed_image_file
    declare -a checksum_file_array

    while read -r partition_name
    do
        image_file="${backup_directory}/${block_device_directory}/${partition_name}.img"
        compressed_image_file="${image_file}.xz"
        checksum_file_array+=("${compressed_image_file}.b2")
    done <<< "${partition_name_list}"

    outputCurrentStep "Verifying archive checksum using: '${checksum_file_array[*]}'..." "normal"
    executeChecksumVerifyCommand "${checksum_file_array[@]}"
}

main()
{
    # TODO: add possibility to set options via "getopt"
    checkDeviceConnection "device"

    saveSystemInformation "device"

    rebootDevice "recovery"

    checkDeviceConnection "recovery"

    saveSystemInformation "recovery"

    savePartitionsAsImages

    rebootDevice "device"

    archiveImages

    # TODO: add switch in configuration file (default on). add hint, that this
    #       is preferred, if the backup is transferred via the network.
    verifyArchiveIntegrity

    generateChecksums

    # TODO: generate "checksums.b2" for "${system_information_array[@]}" and "${decrypted_files_array[@]}" here.

    # TODO: add switch in configuration file (default on). add hint, that this
    #       is preferred, if the backup is transferred via the network.
    verifyArchiveChecksums
}

main
