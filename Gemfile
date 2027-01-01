Encoding.default_external = Encoding::UTF_8
Encoding.default_internal = Encoding::UTF_8

source "https://rubygems.org"
git_source(:github) { |repo| "https://github.com/#{repo}" }

gemspec

# Intentional while metanorma/metanorma#2158 is open: specs must run against the
# unmerged shared schema (security and recipient). The pull request is held as
# "Do not merge yet" until that one is merged and this line is back on "main".
gem "metanorma", github: "metanorma/metanorma", branch: "ra/fix-for-2413-metanorma-1"
gem "kaleidl", "~> 0.1" # LADL label-style profile engine (metanorma-document#215 item 5)
gem "nokogiri", group: :test

group :development, :test do
  gem "rubocop-rake"
  gem "rubocop-rspec"
  gem "sassc-embedded", "~> 1"
end

eval_gemfile("Gemfile.devel") rescue nil
