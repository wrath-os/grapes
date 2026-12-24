#!/bin/sh
exec wrath-fleet "$(jq -r .verb "$WRATH_INPUT")" "$@"
