#include "hidden_user.hpp"

#include "myproj/hidden/hidden.hpp"

namespace hidden_user {
int use() {
    return hidden::shown() + hidden::unexported();
}
} // namespace hidden_user
