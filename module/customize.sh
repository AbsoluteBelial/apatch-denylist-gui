#!/system/bin/sh
ui_print "- Installing Denylist GUI for APatch"
set_perm "$MODPATH/denyctl.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm_recursive "$MODPATH/webroot" 0 0 0755 0644
ui_print "- Open it via APatch -> Modules -> Denylist GUI -> Open"
ui_print "- Or tap Action for a quick status check & crash scan"
