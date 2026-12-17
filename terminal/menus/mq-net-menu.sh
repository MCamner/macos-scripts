#!/usr/bin/env bash

# Renders the Network action inventory without a launcher header.
render_net_panel() {
  local width panel_color
  width="$(surface_terminal_width)"
  panel_color="$(surface_panel_color)"

  surface_panel_header "MQlaunch / Network" "Network" "$width" "$panel_color"
  surface_menu_section "STATUS" "$width" "$panel_color"
  surface_split_row "1. Network overview" "2. Connectivity test" "$width" "$panel_color"
  surface_split_row "3. DNS + gateway" "4. Wi-Fi / netpulse" "$width" "$panel_color"
  surface_row "" "$width" "$panel_color"
  surface_menu_section "TOOLS" "$width" "$panel_color"
  surface_split_row "5. Copy network report" "6. Port scan" "$width" "$panel_color"
  surface_split_row "7. Network quality" "8. Network ghost" "$width" "$panel_color"
  surface_split_row "9. Open Network Settings" "" "$width" "$panel_color"
  surface_menu_section "" "$width" "$panel_color"
  surface_row "Status: ready" "$width" "$panel_color"
  surface_menu_navigation "$width" "$panel_color"
  surface_bottom "$width" "$panel_color"
  surface_menu_compact || printf '\n'
}

# Prints the classic menu with its launcher header.
print_net_menu() {
  print_header
  render_net_panel
}

# Routes the net menu selection to the matching action.
handle_net_menu_choice() {
  local choice="$1"

  case "$choice" in
    1) show_network_info ;;
    2) ping_test ;;
    3) show_dns_gateway ;;
    4) run_network_pulse ;;
    5) copy_network_info ;;
    6) "$BASE_DIR/tools/scripts/port-scan.sh"; pause_enter ;;
    7) run_network_quality ;;
    8) run_network_ghost ;;
    9) open_network_settings ;;
    /|:*|@*) mq_panel_menu_command "$choice" ;;
    x|X|exit) mq_menu_exit ;;
    b|B|back) mq_menu_back; return 1 ;;
    *) echo "${C_ERR}Invalid net selection:${C_RESET} $choice"; pause_enter ;;
  esac

  return 0
}

# Keeps the net menu interactive until the user backs out.
net_menu_loop() {
  local choice panel_title="MQlaunch / Network"
  [[ "${1:-}" != system ]] || panel_title="MQlaunch / System / Network"
  [[ "${1:-}" != dev-menus ]] || panel_title="MQlaunch / Dev / Menus / Network"

  while true; do
    if command -v mq_panel_menu_enabled >/dev/null 2>&1 && mq_panel_menu_enabled && mq_panel_menu_read network "$panel_title" render_net_panel; then
      choice="$REPLY"
    else
      print_net_menu
      read_menu_choice "" "network" || return
      choice="$REPLY"
    fi
    echo

    if ! handle_net_menu_choice "$choice"; then
      break
    fi
  done
}

# Opens net menu.
open_net_menu() {
  net_menu_loop "$@"
}
