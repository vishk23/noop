#!/bin/sh
# Downloads the two public datasets StressBench reads into Tools/StressBench/data (or $STRESSBENCH_DATA).
# MMASH: ODbL 1.0. Non-EEG: ODC Attribution. Neither is committed; the folder is ignored by git.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
data=${STRESSBENCH_DATA:-$here/data}
mkdir -p "$data/mmash" "$data/noneeg"
cd "$data/mmash"
curl -sSL -o mmash.zip https://physionet.org/static/published-projects/mmash/multilevel-monitoring-of-activity-and-sleep-in-healthy-people-1.0.0.zip
unzip -q -o mmash.zip
unzip -q -o multilevel-monitoring-of-activity-and-sleep-in-healthy-people-1.0.0/MMASH.zip
cd "$data/noneeg"
curl -sSL -o noneeg.zip https://physionet.org/static/published-projects/noneeg/non-eeg-dataset-for-assessment-of-neurological-status-1.0.0.zip
unzip -q -o noneeg.zip
echo "data in $data"
