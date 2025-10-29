if [ -f "$HOME/config/.calibretoobsidian.cfg" ]; then
    source ~/config/.calibretoobsidian.cfg
else
    cp ./template.cfg ~/config/.calibretoobsidian.cfg
    source ~/config/.calibretoobsidian.cfg
fi


declare -A languages
languages["eng"]="en-US"
languages["spa"]="es-ES"
languages["fra"]="fr-FR"
languages["por"]="pt-BR"
languages["jap"]="ja-JA"

declare -A book
book["title"]=""
book["author"]=""
book["language"]=""
book["year"]=""
book["series"]=""
book["cover"]=""
book["id"]=""
book["type"]=""
book["tags"]=""


log_info() {
    echo "INFO: $1" >&2
}

read_property() {
    grep -oP "<dc:$1[^>]*>\K.*?(?=</dc:$1>)" "$2"
}

read_metadata() {
    metadata="$1metadata.opf"

    title=$(read_property 'title' "$metadata")
    author=$(read_property 'creator' "$metadata")
    language=${languages[$(read_property 'language' "$metadata")]}
    year=$(read_property 'date' "$metadata" | grep -oP '^\d{4}')

    series=$(grep -oP '<meta[^>]*name="calibre:series"[^>]*content="\K[^"]+' "$metadata")
    series_num=$(grep -oP '<meta[^>]*name="calibre:series_index"[^>]*content="\K[^"]+' "$metadata")
    if [ -n "$series" ]; then
        series="$series Vol. $series_num"
    else
        series=""
    fi

    cover=$(find "$1" -type f -iname "cover.*" -printf '%P\n')

    identifier_type=$(grep -oP '<dc:identifier[^>]*opf:scheme="\K[^"]+' "$metadata" | tr '[:lower:]' '[:upper:]')
    identifier=$(grep -oP '<dc:identifier[^>]*opf:scheme="(ISBN|CSTM)"[^>]*>\K.*?(?=</dc:identifier>)' "$metadata")

    if [ -n "$identifier" ]; then
        if [ "$(echo "$identifier_type" | grep -oP 'ISBN')" == "ISBN" ]; then
            identifier_type="ISBN"
        else
            identifier_type="CSTM"
        fi

        identifier="${identifier_type}-${identifier}"
    else
        identifier=""
    fi

    book_type=$(perl -ne '
    if (/<meta\s+name="calibre:user_metadata:#type"[^>]*content="([^"]*)"/) {
        $content = $1;
        $content =~ s/&quot;/"/g;
        if ($content =~ /#value#"\s*:\s*"([^"]+)"/) {
            print "$1\n";
        }
    }' "$metadata")

    tags=$(grep -oP '(?<=<dc:subject>).*?(?=</dc:subject>)' "$metadata" | sed 's/^/  - /')

    book["title"]="$title"
    book["author"]="$author"
    book["language"]="$language"
    book["year"]="$year"
    book["series"]="$series"
    book["cover"]="$1$cover"
    book["id"]="$identifier"
    book["type"]="$book_type"
    book["tags"]="$tags"
}

get_safe_title() {
    echo "$1" | tr -d '\\' | tr -d '/' | sed 's/:/ -/g'
}

check_entry_exists() {
    if [ -f "$entries_dir/$(get_safe_title "${book["title"]}").md" ]; then
        echo "0"
        return 0

    elif [ "$(grep -r --include="*.md" "${book["id"]}" "$entries_dir")" ]; then
        echo "2"
        return 0

    else
        echo "1"
        return 1
    fi
}

normalize() {
    echo "$1" | \
        tr '[:upper:]' '[:lower:]' | \
        sed -E 's/:[ ]+/-/g' | \
        sed -E 's/ -|– /-/g' | \
        sed 's/ /-/g' | \
        tr -d '!' | \
        tr -d ',' | \
        tr "'" '-' | \
        tr '’' '-' | \
        tr -d '.' | \
        sed -E 's/-+/-/g' | \
        sed -E 's/^-|-$//g'
}

create_property() {
    sed -i -e "s/#${1^^}#/${book["$1"]}/g" "$2"
}

create_entry() {
    entry_name="$entries_dir/$(get_safe_title "${book["title"]}").md"
    cp "$entry_template" "$entry_name"
    
    create_property 'title' "$entry_name"
    create_property 'series' "$entry_name"
    create_property 'author' "$entry_name"
    create_property 'language' "$entry_name"
    create_property 'year' "$entry_name"
    create_property 'id' "$entry_name"
    create_property 'type' "$entry_name"

    sed -i '$d' "$entry_name"
    echo "${book["tags"]}" >> "$entry_name"
    echo "---" >> "$entry_name"

    cover_ext=$(echo ${book["cover"]} | grep -oP '\K\.[^.]+$')
    normalized_title=$(normalize "${book["title"]}")
    
    cp "${book["cover"]}" "$covers_dir/$normalized_title$cover_ext"

    sed -i -e "s/#COVER#/[[$normalized_title$cover_ext]]/g" "$entry_name"
}

update_property() {
    if [ "$(grep -oP "(?<=$1: \")[^\"]+(?=\")" "$2")" != "${book["$1"]}" ]; then
        sed -i -e "s/$(grep "$1: " "$2")/$1: \"${book["$1"]}\"/g" "$2"

        log_info "Updated $1 of ${book["title"]} to ${book["$1"]}"
        return 0
    fi

    return 1
}

update_entry() {
    entry_name="$entries_dir/$(get_safe_title "${book["title"]}").md"

    update_property 'series' "$entry_name"
    update_property 'author' "$entry_name"
    update_property 'language' "$entry_name"
    update_property 'year' "$entry_name"
    update_property 'id' "$entry_name"
    update_property 'type' "$entry_name"

    cover_ext=$(echo ${book["cover"]} | grep -oP '\K\.[^.]+$')
    normalized_title=$(normalize "${book["title"]}")
    cover=$(find "$covers_dir" -type f -iname "$normalized_title.*" -printf '%P\n')

    if [ -n "$cover" ]; then
        if [ "$(md5sum "$covers_dir/$cover" | awk '{ print $1 }')" != "$(md5sum "${book["cover"]}" | awk '{ print $1 }')" ]; then
            rm "$covers_dir/$cover"

            cp "${book["cover"]}" "$covers_dir/$normalized_title$cover_ext"

            sed -i -e "s/$(grep "cover: " "$entry_name" | sed 's/[].[\*^$\/]/\\&/g')/cover: \"\[\[$normalized_title$cover_ext\]\]\"/g" "$entry_name"
            log_info "Updated the image file of ${book["title"]} to $normalized_title$cover_ext"
        fi

    else
        cp "${book["cover"]}" "$covers_dir/$normalized_title$cover_ext"

        sed -i -e "s/$(grep "cover: " "$entry_name" | sed 's/[].[\*^$\/]/\\&/g')/cover: \"\[\[$normalized_title$cover_ext\]\]\"/g" "$entry_name"
        
        log_info "Updated the link to the image of ${book["title"]} to $normalized_title$cover_ext"
    fi

    tags=$(sed -n '/^tags:/{
        p
        :a
        n
        /^[[:space:]]*$/p
        /^[[:space:]]\+/{
            p
            ba
        }
    }' "$entry_name")

    replacement_tags="tags:
${book["tags"]}"

    if [ "$tags" != "$(printf '%s' "$replacement_tags")" ]; then
        perl -i -0777 -pe '
  s/^tags:\n(?:  - .*\n)*/tags:\n'"$(printf '%s\n' "${book["tags"]}")"'\n/m
' "$entry_name"

        log_info "Updated tags of ${book["title"]}"
    fi
}

update_title() {
    entry_name=$(grep -rl --include="*.md" "${book["id"]}" "$entries_dir")
    image_name=""

    coversum=$(md5sum "${book["cover"]}" | awk '{ print $1 }')
    normalized_title=$(normalize "${book["title"]}")

    for file in "$covers_dir"/*; do
        cover_ext=$(echo $file | grep -oP '\K\.[^.]+$')

        if [ "$(md5sum "$file" | awk '{ print $1 }')" == "$coversum" ]; then
            mv "$file" "$covers_dir/$normalized_title$cover_ext"

            sed -i -e "s/$(grep "cover: " "$entry_name" | sed 's/[].[\*^$\/]/\\&/g')/cover: \"\[\[$normalized_title$cover_ext\]\]\"/g" "$entry_name"

            break
        fi
    done

    sed -i -e "s/$(grep "title: " "$entry_name")/title: \"${book["title"]}\"/g" "$entry_name"

    mv "$entry_name" "$entries_dir/$(get_safe_title "${book["title"]}").md"

    log_info "Updated title to ${book["title"]}"
}

read_author_dir() {
    for dir in "$1"/*/; do
        if [ -d "$dir" ]; then
            read_metadata "$dir"

            exists=$(check_entry_exists)
            if [ "$exists" == "0" ]; then
                update_entry

            elif [ "$exists" == "2" ]; then
                update_title
                update_entry

            else
                create_entry
                echo "CREATED: ${book["author"]} - ${book["title"]}"
            fi
        fi
    done
}

read_library_dir() {
    for dir in "$library_dir"/*/; do
        if [ -d "$dir" ]; then
            read_author_dir "$dir"
        fi
    done
}

read_library_dir

