#!/bin/bash
# Generate weekly report

REPORT="reports/weekly-$(date +%Y-%W).org"
mkdir -p reports

cat > "$REPORT" << EOF
#+title: Weekly Report - Week $(date +%W), $(date +%Y)
#+date: $(date +'%Y-%m-%d')

* Summary

* Completed This Week
$(grep -h "^\* DONE" tasks/*.org | grep -E "CLOSED:.*\[$(date +%Y-%m)" | head -10)

* In Progress
$(grep -h "^\* IN-PROGRESS" tasks/*.org | head -10)

* Upcoming
$(grep -h "DEADLINE:.*<$(date -d '+7 days' +%Y-%m)" tasks/*.org | head -10)

* Risks and Issues

* Decisions Made

* Next Week's Priorities
1. 
2. 
3. 
EOF

echo "Weekly report generated: $REPORT"

