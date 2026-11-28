// The engine's long-lived entry: FreeCAD starts once (fcw_start: FreeCADCmd's main up to its run phase, src/Main/MainCmd.cpp) and then
// runs any number of requests in the same interpreter and documents (fcw_run). It never tears down: FreeCAD's teardown traps in wasm
// after a job that used Part, Sketcher and PartDesign, so the Web Worker that holds the engine is terminated instead.
// Compiled with MainCmd.cpp's own flags (build.sh).
#include "FCConfig.h"

#include <cstdio>
#include <string>

#include <emscripten/emscripten.h>

#include <App/Application.h>
#include <Base/Exception.h>
#include <Base/Interpreter.h>

extern "C" {

// 0 once FreeCAD runs; a later call answers the first one's result.
EMSCRIPTEN_KEEPALIVE int fcw_start()
{
    static int state = -1;
    if (state != -1) {
        return state;
    }
    setlocale(LC_ALL, "");
    setlocale(LC_NUMERIC, "C");
    auto& config = App::Application::Config();
    config["ExeName"] = "FreeCAD";
    config["ExeVendor"] = "FreeCAD";
    config["AppDataSkipVendor"] = "true";
    config["RunMode"] = "Exit";
    config["LoggingConsole"] = "1";
    static char arg0[] = "FreeCADCmd";
    static char* argv[] = {arg0, nullptr};
    int argc = 1;
    try {
        App::Application::init(argc, argv);
        state = 0;
    }
    catch (const Base::Exception& e) {
        std::fprintf(stderr, "fcw_start: %s\n", e.what());
        state = 1;
    }
    catch (...) {
        std::fprintf(stderr, "fcw_start: unknown error\n");
        state = 2;
    }
    return state;
}

// Runs `code` in __main__ and answers what it left in __main__._fcw_out (a str); "" when the code raised (shown on stderr).
EMSCRIPTEN_KEEPALIVE const char* fcw_run(const char* code)
{
    static std::string out;
    out.clear();
    Base::PyGILStateLocker lock;
    PyObject* globals = PyModule_GetDict(PyImport_AddModule("__main__"));
    PyDict_SetItemString(globals, "_fcw_out", Py_None);
    try {
        PyObject* result = PyRun_String(code, Py_file_input, globals, globals);
        if (!result) {
            // (not PyErr_Print: on a SystemExit it ends the interpreter, which every later request needs)
            PyObject* raised = PyErr_GetRaisedException();
            if (raised) {
                PyErr_DisplayException(raised);
                Py_DECREF(raised);
            }
            return out.c_str();
        }
        Py_DECREF(result);
        PyObject* value = PyDict_GetItemString(globals, "_fcw_out");
        if (value && PyUnicode_Check(value)) {
            out = PyUnicode_AsUTF8(value);
        }
    }
    catch (const Base::Exception& e) {
        std::fprintf(stderr, "fcw_run: %s\n", e.what());
    }
    catch (const std::exception& e) {
        std::fprintf(stderr, "fcw_run: %s\n", e.what());
    }
    catch (...) {
        std::fprintf(stderr, "fcw_run: unknown error\n");
    }
    return out.c_str();
}
}
