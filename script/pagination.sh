#!/bin/bash
# pagination.sh - Paginate org-mode items

PAGE_SIZE=${PAGE_SIZE:-20}
PAGE=${PAGE:-1}
SORT_BY=${SORT_BY:-"created"}
FILTER=${FILTER:-""}

paginate_org_files() {
    local dir=$1
    local total=$(find "$dir" -name "*.org" -type f | wc -l)
    local start=$(( (PAGE - 1) * PAGE_SIZE + 1 ))
    local end=$(( PAGE * PAGE_SIZE ))
    
    echo "#+title: Items (Page $PAGE of $(( (total + PAGE_SIZE - 1) / PAGE_SIZE )))"
    echo "#+options: toc:nil"
    echo ""
    echo "Total items: $total | Showing: $start-$end"
    echo ""
    
    find "$dir" -name "*.org" -type f | \
        sort_org_files | \
        apply_filter | \
        sed -n "${start},${end}p" | \
        while read -r file; do
            echo "* [[file:$file][$( extract_title "$file" )]]"
            echo "  Created: $( extract_property "$file" "CREATED" )"
            echo "  Status: $( extract_property "$file" "STATUS" )"
            echo ""
        done
}
