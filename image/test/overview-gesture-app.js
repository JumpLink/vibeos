// overview-gesture-test.sh's app: a window for the overview to show (the shell turns its swipes off while no window is
// open). Quits on any line on stdin.
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Gtk from 'gi://Gtk?version=4.0';

const app = new Gtk.Application({application_id: 'test.vibeos.OverviewGesture'});
app.connect('activate', () => {
    const win = new Gtk.ApplicationWindow({application: app, title: 'overview-gesture'});
    win.set_child(new Gtk.Label({label: 'overview-gesture', vexpand: true, hexpand: true}));
    win.present();
    const input = new Gio.DataInputStream({base_stream: new Gio.UnixInputStream({fd: 0})});
    input.read_line_async(GLib.PRIORITY_DEFAULT, null, () => app.quit());
});
app.run([]);
