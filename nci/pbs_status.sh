#! /bin/bash

# This script checks the status of a job that has been submitted to PBS Pro by Snakemake
# The script parses the results of 'qstat' and returns either 
#    - "running" (which includes "queued"
#    - "success" 
#    - "failed"

jobid=$1

log=logs/joblogs/job_status.log

# Make sure error log exists
if [ ! -f $log ]; then
    mkdir -p logs/joblogs
    echo -e "time\t\tjobid\t\tstatus" > $log
fi

# Check time of last poll and exit with "running" if less than two minutes have elapsed
# Only well-formed "<epoch>\t<jobid>\t<status>" lines (the unknown-status branch
# also appends raw qstat output, which must not be parsed as a timestamp).
poll_lines() { grep -E "^[0-9]+"$'\t'"${jobid}"$'\t' "$log"; }
if poll_lines | grep -q .; then
    last_time=$(poll_lines | tail -n 1 | cut -d $'\t' -f 1)
    current_time=$(date +%s)
    time_diff=$(( "$current_time" - "$last_time" ))
    if [ "$time_diff" -le 120 ]; then
        echo "running"
        exit
    fi
fi

# Poll job scheduler for job status and exit code 
# Return running/success/failed as appropriate
status=$(qstat -x $jobid | grep $jobid | tr -s ' ' | cut -d ' ' -f5)
echo -e "$(date '+%s')\t$jobid\t$status" >> $log
if [[ -z $status ]]; then
    # qstat returned nothing: usually a transient scheduler/qstat hiccup. Reporting
    # "failed" makes snakemake resubmit while the original job is still queued or
    # running (duplicate jobs, burned retries). Report running unless the job has
    # come back empty on the last 5 polls (~10 min), i.e. it really is gone.
    empties=$(poll_lines | tail -n 5 | awk -F'\t' '$3==""' | wc -l)
    if [[ $empties -ge 5 ]]; then
        echo "failed"
    else
        echo "running"
    fi
elif [[ $status == "R" || $status == "Q" || $status == "E" ]]; then
    echo "running"
elif [[ $status == "F" ]]; then
    # check exit code. When this second qstat call fails, such as when it cannot
    # reach the server, answer running so that Snakemake asks again.
    if ! details=$(qstat -x $jobid -f -F dsv); then
        echo "running"
        exit
    fi
    exit_status=$(echo "$details" | sed 's/|/\n/g' | grep Exit_status)
    exit_status=${exit_status##*=}      # full code (was last char only: 10/130 read as 0)
    exit_status=${exit_status//[[:space:]]/}
    echo -e "$(date '+%s')\t$jobid\t$exit_status" >> $log
    if [[ $exit_status == "0" ]]; then
        echo "success"
    else
        echo "failed"
    fi
elif [[ $status == "H" ]]; then
    echo "Job held. Check quota and resource requirements"
else
    # Unknown status, save log
    qstat -x $jobid | grep $jobid >> $log
    echo "failed"
fi
