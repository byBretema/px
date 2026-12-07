include_guard(DIRECTORY)

# A local repo made by tests/prepare.cmake: tag v1 is one commit past the
# commit cmake/deps.lock holds.
px_import_dependency(locked::dep
  REPOSITORY  "${PROJECT_SOURCE_DIR}/lock_repo"
  TAG         v1
  INCLUDE_DIR .
)
