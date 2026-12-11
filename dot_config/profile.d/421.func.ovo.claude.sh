# OVO Claude Code wrapper: tags telemetry with resource attributes; the exporter endpoint comes from managed settings
claude-ovo() {
	local -
	set -o pipefail

	local repo username

	repo=$(git remote get-url origin 2> /dev/null | gsed 's/.*github\.com[:/]\(.*\)$/\1/' | gsed 's/\.git$//')
	repo="${repo:-$(gbasename "$PWD")}"

	username=$(git config user.name 2> /dev/null || echo "unknown")
	username=$(printf '%s' "$username" | gsed 's/ /_/g')

	OTEL_RESOURCE_ATTRIBUTES="gcp.project_id=agentic-engineering-prod,repo=${repo},org=ovo,service.instance.id=$(hostname),user.name=${username}"
	export OTEL_RESOURCE_ATTRIBUTES

	command claude "$@"
}
