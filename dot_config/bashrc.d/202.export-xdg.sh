# Define XDG Base directory environment variables.
export XDG_CACHE_HOME="$HOME/.cache"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_STATE_HOME="$HOME/.local/state"

gmkdir -p "$XDG_CACHE_HOME"

export COLIMA_HOME="$XDG_CONFIG_HOME/colima"
