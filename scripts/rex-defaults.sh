#!/usr/bin/env bash
# Rex app preferences: skip first-run onboarding, allow Remote Control, and
# apply shared appearance.
#
# Usage: rex-defaults.sh [DOMAIN]
#   DOMAIN defaults to com.superlogical.rex (current user). Pass a plist path
#   without .plist (e.g. ~agent/Library/Preferences/com.superlogical.rex) to
#   seed another user's prefs (run under sudo; caller fixes ownership).
# Quit Rex first when targeting the running user, or it may overwrite these.
set -euo pipefail

domain="${1:-com.superlogical.rex}"
w() { defaults write "$domain" "$@"; }

w Onboarding.firstRun -string not-needed
# Remote Control: accept actions from the rex CLI (e.g. rex -C <client> do
# client.host.add), from this user or over the tailnet as Rex already allows.
w rex.client.remoteControl -bool true
w Workspace.activityGrouping -string priority
w Workspace.activityGroupingResetToPriority -bool true
w Workspace.appIcon -string default
w Workspace.darkThemeID -string merino-dark
w Workspace.lightThemeID -string merino-light
w Workspace.inactivePaneFadeMode -string both
w Workspace.paneDensity -string compact
w Workspace.tabIconTintMode -string off
w Workspace.terminalFontName -string "JetBrainsMono Nerd Font Mono"
w Workspace.usesStandardInactiveWindowPaneStyles -bool true
