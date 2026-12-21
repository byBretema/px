# A STATIC module lib whose module imports another lib's.
px_make_lib(shapes STATIC DEPS myproj::mathm)
