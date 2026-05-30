#!/bin/bash

shopt -s nullglob

for json in *.info.json; do

    # Extract video ID from JSON first
    video_id=$(jq -r '.id // empty' "$json")

    # Fallback: try extracting 11-char YouTube ID from filename
    if [[ -z "$video_id" ]]; then
        video_id=$(echo "$json" | grep -oE '[A-Za-z0-9_-]{11}' | head -n1)
    fi

    # Skip if still missing
    if [[ -z "$video_id" ]]; then
        echo "Could not determine video ID for: $json"
        continue
    fi

    identifier="youtube-$video_id"

    # Find associated files using video ID
    video_file=$(find . -maxdepth 1 -type f | grep "$video_id" | grep -Ei '\.(mp4|mkv|webm)$' | head -n1)

    thumb_file=$(find . -maxdepth 1 -type f | grep "$video_id" | grep -Ei '\.(jpg|jpeg|png|webp)$' | head -n1)

    desc_file=$(find . -maxdepth 1 -type f | grep "$video_id" | grep '\.description$' | head -n1)

    # Extract metadata
    title=$(jq -r '.title // "Unknown Title"' "$json")
    uploader=$(jq -r '.uploader // "Unknown Creator"' "$json")
    upload_date=$(jq -r '.upload_date // empty' "$json")
    original_url=$(jq -r '.webpage_url // empty' "$json")
    description_text=$(jq -r '.description // empty' "$json")

    echo "======================================="
    echo "Uploading: $identifier"
    echo "Title: $title"
    echo "Creator: $uploader"
    echo "Video: $video_file"
    echo "Thumbnail: $thumb_file"
    echo "Description: $desc_file"
    echo "======================================="

    files=()

    [[ -n "$video_file" ]] && files+=("$video_file")
    files+=("$json")
    [[ -n "$desc_file" ]] && files+=("$desc_file")
    [[ -n "$thumb_file" ]] && files+=("$thumb_file")

    ia upload "$identifier" "${files[@]}" \
        --metadata="mediatype:movies" \
        --metadata="collection:opensource_movies" \
        --metadata="title:$title" \
        --metadata="creator:$uploader" \
        --metadata="date:$upload_date" \
        --metadata="originalurl:$original_url" \
        --metadata="description:$description_text"

done
