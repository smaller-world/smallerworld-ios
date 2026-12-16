#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "open3"

mac_app_cli = "/Applications/Tailscale.app/Contents/MacOS/Tailscale"
tailscale = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR)
  .map { |directory| File.join(directory, "tailscale") }
  .find { |path| File.file?(path) && File.executable?(path) }
tailscale ||= mac_app_cli if File.executable?(mac_app_cli)
abort "Install Tailscale and make its CLI available on PATH." unless tailscale

stdout, stderr, status = Open3.capture3(tailscale, "status", "--json")
abort "Tailscale status failed. Open Tailscale and connect the Mac to your tailnet.\n#{stderr}#{stdout}" unless status.success?

tailnet_status = JSON.parse(stdout)
abort "Connect this Mac to your tailnet in Tailscale and rerun setup." unless tailnet_status["BackendState"] == "Running"

host = tailnet_status.dig("Self", "DNSName").to_s.delete_suffix(".").downcase
label = /[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?/
unless host.match?(/\A#{label}\.#{label}\.ts\.net\z/)
  abort "This Mac has no valid Tailscale HTTPS hostname. Check MagicDNS and rerun setup."
end

xcconfig = File.expand_path("../Local.xcconfig", __dir__)
original = File.exist?(xcconfig) ? File.read(xcconfig) : ""

# Put the generated setting last so it takes precedence over earlier includes.
updated = original.gsub(/^[ \t]*DEV_HOST[ \t]*=[^\n]*(?:\n|\z)/, "")
updated += "\n" unless updated.empty? || updated.end_with?("\n")
updated += "DEV_HOST = #{host}\n"

File.write(xcconfig, updated) unless original == updated
puts "Configured https://#{host} for iOS Debug."
