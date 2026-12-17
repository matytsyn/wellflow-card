#!/bin/bash
set -euo pipefail

if (( $# > 1 )); then
    printf 'Использование: %s [каталог установки]\n' "$0" >&2
    exit 2
fi

destination="${1:-$HOME/Applications}"
if [[ "$destination" != /* ]]; then destination="$PWD/$destination"; fi
app="$("$(dirname "$0")/build.sh" "$destination")"
/usr/bin/open "$app"
printf 'Приложение установлено в %s\n' "$app"
