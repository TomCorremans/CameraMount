"""Finder layout used by dmgbuild. All positions are in points."""
import os

app = os.path.abspath(defines["app"])
files = [app]
symlinks = {"Applications": "/Applications"}
icon_locations = {"Camera Mount.app": (165, 175), "Applications": (475, 175)}
window_rect = ((180, 130), (640, 396))
background = os.path.abspath(defines["background"])
icon_size = 116
text_size = 14
show_toolbar = False
show_status_bar = False
show_sidebar = False
show_pathbar = False
default_view = "icon-view"
format = "UDZO"
filesystem = "HFS+"
