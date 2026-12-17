# dmgbuild settings for the Mouse Unleashed disk image. Paths are passed in
# with -D by scripts/make-dmg.sh.
app = defines["app"]
background = defines["background"]

format = "UDZO"
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}
icon_size = 112
text_size = 13
window_rect = ((200, 120), (600, 400))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
icon_locations = {
    "Mouse Unleashed.app": (160, 210),
    "Applications": (440, 210),
}
