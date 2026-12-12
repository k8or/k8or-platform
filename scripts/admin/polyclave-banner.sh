# shellcheck shell=bash
# ~/.polyclave-banner.sh — Polyclave login banner. Shown once per login, in interactive shells only.
# Installed by adding one line to ~/.bashrc:  [ -f ~/.polyclave-banner.sh ] && . ~/.polyclave-banner.sh

polyclave_banner() {
  local big small
  local LC_ALL=C.UTF-8   # count box characters, not bytes, when splitting into colors
  big=(
    '██████╗  ██████╗ ██╗  ██╗   ██╗ ██████╗██╗      █████╗ ██╗   ██╗███████╗'
    '██╔══██╗██╔═══██╗██║  ╚██╗ ██╔╝██╔════╝██║     ██╔══██╗██║   ██║██╔════╝'
    '██████╔╝██║   ██║██║   ╚████╔╝ ██║     ██║     ███████║██║   ██║█████╗'
    '██╔═══╝ ██║   ██║██║    ╚██╔╝  ██║     ██║     ██╔══██║╚██╗ ██╔╝██╔══╝'
    '██║     ╚██████╔╝███████╗██║   ╚██████╗███████╗██║  ██║ ╚████╔╝ ███████╗'
    '╚═╝      ╚═════╝ ╚══════╝╚═╝    ╚═════╝╚══════╝╚═╝  ╚═╝  ╚═══╝  ╚══════╝'
  )
  small=(
    ' ___     _       ___ _'
    '| _ \___| |_  _ / __| |__ ___ _____'
    '|  _/ _ \ | || | (__| / _` \ V / -_)'
    '|_| \___/_|\_, |\___|_\__,_|\_/\___|'
    '           |__/'
  )

  # Polyclave colors, left to right: blue, violet, red, yellow, teal, green
  local colors=("47;128;237" "110;86;207" "229;72;77" "245;183;0" "15;163;177" "23;138;74")
  local cols lines line w seg i
  cols="${COLUMNS:-$(tput cols 2>/dev/null || echo 80)}"
  if [ "$cols" -ge 76 ]; then lines=("${big[@]}"); else lines=("${small[@]}"); fi
  w=0
  for line in "${lines[@]}"; do [ "${#line}" -gt "$w" ] && w="${#line}"; done
  seg=$(( (w + 5) / 6 ))

  echo
  for line in "${lines[@]}"; do
    printf '  '
    for i in 0 1 2 3 4 5; do
      printf '\033[38;2;%sm%s' "${colors[$i]}" "${line:$((i * seg)):$seg}"
    done
    printf '\033[0m\n'
  done
  printf '\n  \033[1mMany AI models. One well-tested decision.\033[0m\n'
  printf '  \033[2m%s on %s  |  %s  |  up %s\033[0m\n\n' \
    "${USER:-$(whoami)}" "$(hostname)" "$(date '+%a %b %-d, %Y %-I:%M %p %Z')" "$(uptime -p | sed 's/^up //')"
}

if [[ $- == *i* ]] && [ -z "${PC_BANNER_SHOWN:-}" ]; then
  export PC_BANNER_SHOWN=1
  polyclave_banner
fi
