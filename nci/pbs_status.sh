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

# Answer from the job's own log when PBS has written it. Gadi ends the log with a
# usage block that gives the job's id and exit status. The id check skips a log
# left at the same path by an earlier job, such as the first attempt of a retry.
joblog=$(grep -m 1 "^$jobid"$'\t' logs/joblogs/job_log_paths.tsv 2>/dev/null | cut -d $'\t' -f 2)
if [ -f "$joblog" ] && grep -q "Job Id: *$jobid\." "$joblog"; then
    exit_status=$(awk '/^ *Exit Status:/ {print $3}' "$joblog" | tail -n 1)
    if [[ $exit_status =~ ^-?[0-9]+$ ]]; then
        echo -e "$(date '+%s')\t$jobid\tlog:$exit_status" >> $log
        if [[ $exit_status == "0" ]]; then
            echo "success"
        else
            echo "failed"
        fi
        exit
    fi
fi

# Check time of last poll and exit with "running" if less than two minutes have elapsed
if grep -q $jobid $log; then
    last_time=$(grep $jobid $log | tail -n 1 | cut -d $'\t' -f 1)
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
if [[ $status == "R" || $status == "Q" || $status == "E" ]]; then
    echo "running"
elif [[ $status == "F" ]]; then
    # check exit code
    exit_status=$(qstat -x $jobid -f -F dsv | sed 's/|/\n/g' | grep Exit_status)
    exit_status=${exit_status: -1}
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
