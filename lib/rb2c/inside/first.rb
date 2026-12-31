# frozen_string_literal: true

# The first file of `rb2c run`. Ruby asks swap.rb only for a file that something loads, and never for its first one.

file = ARGV.shift

# Ruby gives DATA only to the file that it starts with
text = File.binread(file)
place = text =~ /^__END__\r?\n/ && Regexp.last_match.end(0)
Object.const_set(:DATA, File.new(file).tap { it.seek(place) }) if place

$0 = file
load file
