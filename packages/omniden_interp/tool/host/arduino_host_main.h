// Entry point for the host build: runs setup() once.
extern "C" __attribute__((export_name("run"))) void run() { setup(); }
