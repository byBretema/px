# A stand-in for a system package (system_* cases): one INTERFACE target per
# component asked for, sysdep::<component>.
foreach(component IN LISTS sysdep_FIND_COMPONENTS)
  if(NOT TARGET sysdep::${component})
    add_library(sysdep::${component} INTERFACE IMPORTED)
    set_target_properties(sysdep::${component} PROPERTIES INTERFACE_COMPILE_DEFINITIONS SYSDEP_${component})
  endif()
  set(sysdep_${component}_FOUND TRUE)
endforeach()
