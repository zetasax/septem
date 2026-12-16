#!/usr/bin/perl
# Carica SeptemMedia.dylib dentro /usr/bin/perl (che macOS autorizza a leggere "In riproduzione")
# e chiama la funzione richiesta: septem_stream oppure septem_send.
use strict;
use warnings;
use DynaLoader;

my ($lib, $fn) = @ARGV;
die "uso: septem-media.pl <dylib> <funzione>\n" unless $lib && $fn;
my $handle = DynaLoader::dl_load_file($lib, 0) or die "load: " . DynaLoader::dl_error() . "\n";
my $sym = DynaLoader::dl_find_symbol($handle, $fn) or die "symbol: $fn\n";
my $sub = DynaLoader::dl_install_xsub("main::septem_call", $sym);
&$sub();
