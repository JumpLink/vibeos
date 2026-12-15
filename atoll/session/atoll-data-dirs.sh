# Atoll: in the Atoll session only, /usr/share/atoll first in XDG_DATA_DIRS (the GNOME apps atoll-hide-replaced-apps
# shows) and its xdg/ first in XDG_CONFIG_DIRS (the default apps). gnome-session starts through a login shell,
# which reads this next to vibeos-data-dirs.sh in either order: /usr/share/vibeos is put right behind ours, so that
# VibeOS's script has nothing to add in front of it, and when VibeOS's came first ours still goes before it.
case "${DESKTOP_SESSION:-}:${XDG_SESSION_DESKTOP:-}" in
atoll:* | *:atoll)
	case ":${XDG_DATA_DIRS:-}:" in
	*:/usr/share/atoll:*) ;;
	*)
		case ":${XDG_DATA_DIRS:-}:" in
		*:/usr/share/vibeos:*) _atoll_v= ;;
		*) _atoll_v=/usr/share/vibeos: ;;
		esac
		XDG_DATA_DIRS=/usr/share/atoll:$_atoll_v${XDG_DATA_DIRS:-/usr/local/share/:/usr/share/}
		export XDG_DATA_DIRS
		unset _atoll_v
		;;
	esac
	case ":${XDG_CONFIG_DIRS:-}:" in
	*:/usr/share/atoll/xdg:*) ;;
	*)
		XDG_CONFIG_DIRS=/usr/share/atoll/xdg:${XDG_CONFIG_DIRS:-/etc/xdg}
		export XDG_CONFIG_DIRS
		;;
	esac
	;;
esac
