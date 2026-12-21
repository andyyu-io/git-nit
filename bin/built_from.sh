# Prints built_from.ml: the version in GIT_NIT_REV (nix sets it, as git describe
# would print it), or else what git describe prints for the checkout.
rev=${GIT_NIT_REV:-$(git describe --always --dirty --abbrev=40 2>/dev/null)}
case $rev in
'') echo 'let v : string option = None' ;;
*) echo "let v : string option = Some {|$rev|}" ;;
esac
