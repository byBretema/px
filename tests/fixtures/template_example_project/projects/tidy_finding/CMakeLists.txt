# The template's .clang-tidy must report main.cpp (bugprone-integer-division):
# built on its own by the template_example_project_tidy test, never by `all`.
px_make_exe(tidy_finding)
set_target_properties(tidy_finding PROPERTIES EXCLUDE_FROM_ALL ON)
