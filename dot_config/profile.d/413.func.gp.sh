if command -v git &> /dev/null && command -v rg &> /dev/null && command -v gawk &> /dev/null \
	&& command -v xargs &> /dev/null; then
	function gp() {
		local -
		set -o pipefail

		local dotfiles=false direct_url
		direct_url=$(git remote get-url direct 2> /dev/null) || true
		[[ $direct_url == *github.com-dotfiles-direct:* ]] && dotfiles=true

		local wip_range="origin/HEAD.."
		local wip_hint="If 'origin/HEAD' is MIA, try running \`git remote set-head origin --auto\`."

		if $dotfiles; then
			wip_range="origin/main..main"
			wip_hint="If 'origin/main' is MIA, try running \`git fetch origin\`."
		fi

		local git_log_head
		if ! git_log_head=$(git log --oneline "$wip_range"); then
			echo "$wip_hint"

			return 1
		fi

		local git_wip
		git_wip=$(rg '(WIP:|fixup!) ' <<< "$git_log_head" | gawk '{ print $1 }' | xargs git show)

		if [[ $git_wip != "" ]]; then
			echo "WIP!"
			echo
			echo "$git_wip"

			return 1
		fi

		if $dotfiles; then
			git push direct main && git fetch origin

			return
		fi

		git push "$@"
	}

	export -f gp
fi
