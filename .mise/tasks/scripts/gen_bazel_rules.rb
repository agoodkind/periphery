#!/usr/bin/env ruby

require 'json'

PRODUCTS = {
    "ArgumentParser" => "@swift_argument_parser",
    "SystemPackage" => "@swift-system",
    "Yams" => "@yams",
    "SwiftIfConfig" => "@swift-syntax",
    "SwiftParser" => "@swift-syntax",
    "SwiftSyntax" => "@swift-syntax",
    "XcodeProj" => "@xcodeproj",
    "AEXML" => "@aexml",
}

VISIBILITY = {
    "Frontend" => "@@+generated+periphery_generated//:__pkg__",
}

MACOS_DEPS = [
    "//Sources:XcodeSupport"
]

# The IndexStore target links the library that swift-index-store publishes.
INDEX_STORE_LIBRARY = <<~EOS
    select({
        "@platforms//os:linux": ["@LinuxIndexStore//:libIndexStore"],
        "//conditions:default": ["@StaticIndexStore//:libIndexStore"],
    })
EOS

def parse_json
    JSON.parse(`swift package describe --type json`)
rescue JSON::ParserError => e
    puts "Error parsing JSON: #{e.message}"
    exit 1
end

def target_labels(targets)
    targets.each_with_object({}) do |target, labels|
        labels[target["name"]] = generate_label(target)
    end
end

def generate_label(target)
    "//Sources:#{target["name"]}"
end

def generate_sources(target)
    path = target["path"].split("/").last

    target["sources"].map do |source|
        "#{path}/#{source}"
    end
end

def generate_dependencies(target, target_labels)
    deps = (target["target_dependencies"] || []).map { |dep| "#{target_labels[dep]}" }
    deps += (target["product_dependencies"] || []).map do |dep|
        pkg = PRODUCTS[dep]
        "#{pkg}//:#{dep}"
    end
    deps
end

def quote(deps)
    deps.map { |dep| "\"#{dep}\"" }
end

def generate_attrs(target, name, path, sources, deps, visibility)
    attrs = {
        "name" => "\"#{name}\"",
        "module_name" => "\"#{name}\"",
        "srcs" => sources.map { |src| src }
    }

    macos_deps = MACOS_DEPS & deps
    default_deps = deps - macos_deps

    if macos_deps.any?
        attrs["deps"] = """
        select({
            \"@platforms//os:macos\": [#{quote(deps).join(",\n")}],
            \"//conditions:default\": [#{quote(default_deps).join(",\n")}],
        })
        """
    else
        attrs["deps"] = "[#{quote(deps).sort.join(",")}]" unless deps.empty?
    end

    if visibility
        attrs["visibility"] = "[\"#{visibility}\"]"
    end

    attrs
end

def generate_cc_rule(target)
    path = target["path"].split("/").last
    name = target["name"]
    <<~EOS
    cc_library(
        name = "#{name}",
        srcs = [#{quote(generate_sources(target)).join(", ")}],
        hdrs = glob(["#{path}/include/*.h"]),
        aspect_hints = [":#{name}_swift_interop"],
        includes = ["#{path}/include"],
        linkstatic = True,
    )

    swift_interop_hint(
        name = "#{name}_swift_interop",
        module_name = "#{name}",
    )
    EOS
end

def generate_bazel_rule(path, rule, name, attrs)
    formatted_attrs = attrs.map { |k, v| "    #{k} = #{v}" }.join(",\n")
    formatted_rule = "#{rule}(\n#{formatted_attrs}\n)"

    if rule == "swift_binary"
        return <<~EOS
        #{formatted_rule}

        optimized_swift_binary(
            name = "#{name}_opt",
            target = ":#{name}",
            visibility = [
                "//:__pkg__",
                "@@+generated+periphery_generated//:__pkg__",
            ],
        )
        EOS
    else
        return formatted_rule
    end
end

json = parse_json
labels = target_labels(json["targets"])

rules = json["targets"].map do |target|
    name = target["name"]
    path = target["path"]

    next if path.start_with?("Tests")

    puts generate_label(target)

    next generate_cc_rule(target) if target["module_type"] == "ClangTarget"

    type = target["type"]
    sources = generate_sources(target)
    deps = generate_dependencies(target, labels)

    rule = case type
            when "executable" then "swift_binary"
            when "test" then "swift_test"
            else "swift_library"
            end

    visibility = VISIBILITY[name]
    attrs = generate_attrs(target, name, path, sources, deps, visibility)
    attrs["deps"] += " + #{INDEX_STORE_LIBRARY}" if name == "IndexStore"
    generate_bazel_rule(path, rule, name, attrs)
end

File.write("Sources/BUILD.bazel", <<~EOS)
    load("@rules_cc//cc:defs.bzl", "cc_library")
    load("@rules_swift//swift:swift.bzl", "swift_binary", "swift_interop_hint", "swift_library")
    load("//bazel/internal:opt.bzl", "optimized_swift_binary")  # buildifier: disable=bzl-visibility

    #{rules.join("\n\n")}
EOS

puts
exec("bazel", "run", "//bazel/dev:buildifier.fix")
