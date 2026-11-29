fastfetch() {
  local pm="$HOME/.local/share/fetch-logos/bin/pixelmark"
  if [[ -t 1 && -x "$pm" ]]; then
    if [[ $# -eq 1 ]]; then
      case "$1" in
        -list|--list|list)
          "$pm" pick
          return $?
          ;;
        toggle)
          "$pm" toggle || return $?
          "$pm" decrypt
          return $?
          ;;
        hand|ghost|skull|noir|operator|giant|mecha|city|reaper|grim|scythe|samurai|ronin|kabuto|wolf|hound|dire|dragon|gargoyle|beast|crt|monitor|tv|ufo|alien|saucer|marine|spacemarine|astartes|sentinel|doom|mask|cyberpunk|cyborg|neuromancer|agent|eye|circuit|pyramid|watcher|occult|ritual|hands|oracle|mark|omarchy|default|stock|vanilla|off)
          "$pm" use "$1" || return $?
          "$pm" decrypt
          return $?
          ;;
      esac
    elif [[ $# -eq 0 ]]; then
      "$pm" decrypt
      return $?
    fi
  fi
  command fastfetch "$@"
}
