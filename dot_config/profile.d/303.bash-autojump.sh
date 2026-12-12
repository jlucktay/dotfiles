# Autojump!
if test -r "${PACKAGE_MANAGER_PREFIX:?}/etc/profile.d/autojump.sh"; then
	# shellcheck disable=SC1091
	source "${PACKAGE_MANAGER_PREFIX:?}/etc/profile.d/autojump.sh"
fi
