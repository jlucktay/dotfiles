if command -v go &> /dev/null; then
	function gocover() {
		local t
		t=$(gmktemp --tmpdir gocover.XXXXXX)
		go test -coverprofile="$t" "$@" \
			&& go tool cover -html="$t" \
			&& grm -f "$t"
	}

	export -f gocover
fi
