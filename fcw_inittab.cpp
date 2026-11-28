// Registers the statically linked FreeCAD C++ modules as Python built-ins before Py_Initialize.
#include <Python.h>
extern "C" PyObject* PyInit_Part();
extern "C" PyObject* PyInit_Sketcher();
extern "C" PyObject* PyInit__PartDesign();
extern "C" PyObject* PyInit_Materials();
extern "C" PyObject* PyInit_Spreadsheet();
extern "C" PyObject* PyInit_AssemblyApp();
namespace {
struct Reg {
    Reg() {
        PyImport_AppendInittab("Materials", PyInit_Materials);
        PyImport_AppendInittab("Part", PyInit_Part);
        PyImport_AppendInittab("Sketcher", PyInit_Sketcher);
        PyImport_AppendInittab("_PartDesign", PyInit__PartDesign);
        PyImport_AppendInittab("Spreadsheet", PyInit_Spreadsheet);
        PyImport_AppendInittab("AssemblyApp", PyInit_AssemblyApp);
    }
} reg;
}
