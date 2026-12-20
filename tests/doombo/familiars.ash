import <doombo.ash>
// Copied into the offline fixture. Uses the unmodified script, not test.ash.
void main(string mode) {
    if (mode == "active") { print("ACTIVE " + my_familiar() + " " + res_familiar_out()); return; }
    note_unknown_familiars();
    note_unknown_familiars();
    foreach el in $ints[2,3,4,5,6] print("SPEC " + pile_spec(el) + " = " + pile_projection(el));
}
