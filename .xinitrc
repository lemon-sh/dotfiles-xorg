# enable on nvidia machines
nvidia-settings -l &

eval $(gnome-keyring-daemon --start)
export SSH_AUTH_SOCK
exec i3
