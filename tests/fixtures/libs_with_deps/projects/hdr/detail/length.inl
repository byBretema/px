// Included by hdr.hpp inside namespace hdr, after <string>: not compiled on
// its own (verify_headers skips .inl), installed with the lib's headers.
inline std::size_t length(const std::string& s) {
    return s.size();
}
