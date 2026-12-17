script "relay_Doombo";

void main() {
    string base = "doombo26_" + to_lower_case(my_name()) + "_";
    string op = form_field("op");
    if (op == "") {
        write("<!doctype html><meta charset='utf-8'><title>Doombo</title><h2>Endless Hell Labyrinth</h2>");
        write("<p>Import discovered rooms or refresh the saved map. No adventures or collection requests.</p>");
        write("<button id='full'>Import full map</button><pre id='log'>Ready</pre>");
        write("<script>" + file_to_buffer("doombo-map.js") + "</script>");
        return;
    }
    string [int] index;
    file_to_map(base + "current.txt", index);
    string current = index[0];
    if (op == "index") { write("OK:" + current); return; }
    if (form_field("previous") != current) { write("Map changed. Retry."); return; }
    string active = starts_with(current, "b,") ? "b" : "a";
    string nextSlot = active == "a" ? "b" : "a";
    int part = to_int(form_field("part"));
    if (part < 0 || part > 355) return;
    string suffix = "_" + part + ".txt";
    buffer payload;
    append(payload, form_field("rows"));
    if (op == "save" && length(payload) > 0 && length(payload) < 3000000) {
        string filename = base + nextSlot + suffix;
        if (buffer_to_file(payload, filename) && to_string(file_to_buffer(filename)) == to_string(payload)) write("OK:");
    }
    if (op == "commit" && find(create_matcher("^[0-9]+,[0-9]+,[0-9T:-]+$", to_string(payload)))) {
        index[0] = nextSlot + "," + payload;
        if (map_to_file(index, base + "current.txt")) write("OK:");
    }
}


