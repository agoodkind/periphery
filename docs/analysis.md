---
description: Every kind of result Periphery reports, from unused declarations to Metal functions, with a before and after example for each and the option that enables it.
---

# Analysis

Periphery reports the _declarations_ that lie beyond every entry point of your project. A declaration is a `class`, `struct`, `protocol`, `function`, `property`, `constructor`, `enum`, `typealias`, `associatedtype` and so on. Periphery builds your project to produce the index store, turns it into a graph of what refers to what, marks the entry points (see [Framework conventions and retention](framework-conventions.md)), then walks the graph from those roots: whatever the walk never reaches is reported.

Beyond simple unreferenced declarations, Periphery can find more subtle cases, described below. Most analyses run by default; a few are opt-in, because they are newer, noisier or only useful to some projects. Each opt-in section says how to enable it. Every option is listed in the [options reference](options.md).

## Result kinds

Each result carries an annotation, which is also the kind you give to `report_exclude` (see [Excluding results](excluding-files.md#excluding-results)).

| Annotation | Rule | Enabled by | Section |
|------------|------|------------|---------|
| `unused` | `unused`, `unused-import`, `unused-parameter`, `unused-localized-string`, `unused-metal-function` | default; `unused-metal-function`: `--detect-unused-metal-functions` | [Unused declarations](#unused-declarations) |
| `assignOnlyProperty` | `assign-only-property` | default | [Assign-only properties](#assign-only-properties) |
| `unassignedOptionalProperty` | `unassigned-optional` | `--enable-unassigned-optional-analysis` | [Unassigned optional properties](#unassigned-optional-properties) |
| `redundantProtocol` | `redundant-protocol` | default | [Redundant protocols](#redundant-protocols) |
| `redundantPublicAccessibility` | `redundant-public` | default | [Redundant public accessibility](#redundant-public-accessibility) |
| `redundantOpenAccessibility` | `redundant-open` | `--enable-open-final-analysis` | [Open and final](#open-and-final) |
| `missingFinal` | `missing-final` | `--enable-open-final-analysis` | [Open and final](#open-and-final) |
| `redundantAccessLevel` | `redundant-access-level` | `--enable-redundant-access-level-analysis` | [Redundant access levels](#redundant-access-levels) |
| `emptyExtension` | `empty-extension` | `--enable-empty-extension-analysis` | [Empty extensions](#empty-extensions) |
| `superfluousIgnoreCommand` | `superfluous-ignore` | default | [Superfluous ignore comments](#superfluous-ignore-comments) |
| `unusedAssetCatalogColor` | `unused-asset-color` | `--detect-unused-asset-catalog-colors` | [Asset catalog colors](#asset-catalog-colors) |
| `unusedAssetCatalogImage` | `unused-asset-image` | `--detect-unused-asset-catalog-images` | [Asset catalog images](#asset-catalog-images) |
| `missingMetalFunction` | `missing-metal-function` | `--detect-unused-metal-functions` | [Metal functions](#metal-functions) |
| `testOnly` | `test-only` | `--report-test-only` | [Test-only declarations](#test-only-declarations) |

Unused parameters, imports, localized strings and Metal functions are `unused` results; the JSON `kind` field tells them apart (`var.parameter`, `module`, `localized_string`, `metal_function`), and a `report_exclude` kind can be narrowed with it, e.g. `unused.var.parameter`. Each of them has its own rule.

The rule ids, since 3.30.0, are stable: `periphery list-rules` lists them, and `--enable-rule` and `--disable-rule` turn a rule on or off, see [Rules](configuration.md#rules). The outputs keep the annotation names.

## Unused declarations

The simplest result: a declaration that nothing references, such as a `class` that is no longer used anywhere in your codebase. The message reads `Unused class 'LegacyCache'`.

Before:

```swift
final class LegacyCache { // Unused class 'LegacyCache'
    func purge() {}
}

struct Store {
    func load() -> [String] { [] }
}
```

After:

```swift
struct Store {
    func load() -> [String] { [] }
}
```

Members are reported on their own when their type is used but they are not, and a type reported as a whole does not repeat its members.

A stored instance property of type `Void` initialized by a call, such as `private let setUp: Void = Registry.install()`, or by a read of a static or global `Void` property, such as `private let setUp: Void = Registry.installOnce`, is kept along with what its initializer uses: initializing the instance runs the call, or the lazy initializer of the property it reads, which is the property's purpose. A `static`, global or `lazy` property runs its initializer only on its first read, so it is still reported when nothing reads it.

## Function parameters

Periphery finds unused function parameters. Parameters of protocol requirements and of overridden methods are handled with care, as explained below.

Before:

```swift
func greet(name: String, locale: String) { // 'locale' is unused
    print("Hello " + name)
}
```

After:

```swift
func greet(name: String) {
    print("Hello " + name)
}
```

To keep parameters that callers must pass anyway, see [Unused parameters without a default value](framework-conventions.md#unused-parameters-without-a-default-value). To keep a parameter on purpose, use `// periphery:ignore:parameters` (see [Comment commands](comment-commands.md)).

### Protocol function parameters

An unused parameter of a protocol function is only reported if it is also unused in all implementations.

```swift
protocol Greeter {
    func greet(name: String)
    func farewell(name: String) // 'name' is unused
}

class InformalGreeter: Greeter {
    func greet(name: String) {
        print("Sup " + name + ".")
    }

    func farewell(name: String) { // 'name' is unused
        print("Cya.")
    }
}
```

> [!TIP]
> You can ignore all unused parameters of protocols and their conforming functions with [`--retain-unused-protocol-func-params`](options.md).

### Overrides

Similar to protocols, parameters of overridden functions are only reported if they are also unused in the base function and all overriding functions.

```swift
class BaseGreeter {
    func greet(name: String) {
        print("Hello.")
    }

    func farewell(name: String) { // 'name' is unused
        print("Goodbye.")
    }
}

class InformalGreeter: BaseGreeter {
    override func greet(name: String) {
        print("Sup " + name + ".")
    }

    override func farewell(name: String) { // 'name' is unused
        print("Cya.")
    }
}
```

### Foreign protocols and classes

Unused parameters of protocols or classes defined in foreign modules (e.g. Foundation) are always ignored, since you do not have access to modify the base function declaration.

### Imposed signatures

Some functions cannot lose a parameter without breaking code that does not call them directly, so their unused parameters are ignored:

- A function used as a value rather than called, e.g. passed as an argument (`values.map(transform)`), assigned (`let make = Factory.make`), or the target of a `#selector`. The overrides of such a method are covered too.
- A Swift Testing `@Test` function, whose parameters receive the test arguments.
- A method of a `@resultBuilder` type that the compiler calls implicitly (see [Result builders](framework-conventions.md#result-builders)).

### fatalError functions

Unused parameters of functions that simply call `fatalError` are also ignored. Such functions are often unimplemented required initializers in subclasses.

```swift
class Base {
    let param: String

    required init(param: String) {
        self.param = param
    }
}

class Subclass: Base {
    init(custom: String) {
        super.init(param: custom)
    }

    required init(param: String) {
        fatalError("init(param:) has not been implemented")
    }
}
```

## Generic type parameters

An unused generic parameter of a function or method is reported.

Before:

```swift
func describe<T, U>(_ value: T) -> String { // 'U' is unused
    String(describing: value)
}
```

After:

```swift
func describe<T>(_ value: T) -> String {
    String(describing: value)
}
```

The generic parameters of a `struct`, `class`, `enum` or `actor` are not reported by default, because a parameter that appears in no member is often deliberate: a phantom type distinguishes specializations at compile time (`Tagged<UserTag>`, typed identifiers, units, state machines), and removing it breaks every specialization. The opt-in [`--report-unused-type-parameters`](options.md) (`report_unused_type_parameters: true`) reports them as well:

```swift
// 'Tag' is reported only with --report-unused-type-parameters
struct Tagged<Tag> {
    let raw: Int
}
```

## Redundant protocols

A protocol that is conformed to by an object is not truly used unless it is also used as an existential type, or to specialize a generic method or class. Periphery identifies such redundant protocols, whether one or several types conform to them. The result is `redundantProtocol`, and each conformance is listed as a related location (`Redundant protocol conformance 'MyProtocol'`).

Before:

```swift
protocol MyProtocol { // 'MyProtocol' is redundant
    func someMethod()
}

// 'MyProtocol' conformance is redundant
class MyClass1: MyProtocol {
    func someMethod() {
        print("Hello from MyClass1!")
    }
}

// 'MyProtocol' conformance is redundant
class MyClass2: MyProtocol {
    func someMethod() {
        print("Hello from MyClass2!")
    }
}

let myClass1 = MyClass1()
myClass1.someMethod()

let myClass2 = MyClass2()
myClass2.someMethod()
```

Although both implementations of `someMethod` are called, at no point does an object take on the type of `MyProtocol`. The protocol itself is redundant, and there is no benefit in `MyClass1` or `MyClass2` conforming to it.

After:

```swift
class MyClass1 {
    func someMethod() {
        print("Hello from MyClass1!")
    }
}

class MyClass2 {
    func someMethod() {
        print("Hello from MyClass2!")
    }
}
```

Just like the methods and properties of an object, individual requirements of a used protocol can be identified as unused:

```swift
protocol MyProtocol {
    var usedProperty: String { get }
    // 'unusedProperty' is unused
    var unusedProperty: String { get }
}

class MyConformingClass: MyProtocol {
    var usedProperty: String = "used"
    // 'unusedProperty' is unused
    var unusedProperty: String = "unused"
}

class MyClass {
    let conformingClass: MyProtocol

    init() {
        conformingClass = MyConformingClass()
    }

    func perform() {
        print(conformingClass.usedProperty)
    }
}

let myClass = MyClass()
myClass.perform()
```

Here `MyProtocol` is itself used and cannot be removed. However, since `unusedProperty` is never called on `MyConformingClass`, Periphery can tell that the declaration of `unusedProperty` in `MyProtocol` is unused too, and can be removed along with its implementation.

## Enumerations

Along with unused enumerations, Periphery identifies individual unused enum cases.

Before:

```swift
enum Direction {
    case north
    case south
    case diagonal // Unused enum element 'diagonal'
}
```

After:

```swift
enum Direction {
    case north
    case south
}
```

Plain enums that are not raw representable, i.e. that _don't_ have a `String`, `Character`, `Int` or floating-point raw value type, can be reliably analysed. Enumerations that _do_ have a raw value type can be built dynamically, and are therefore assumed to be used:

```swift
enum MyEnum: String {
    case myCase
}

func someFunction(value: String) {
    if let myEnum = MyEnum(rawValue: value) {
        somethingImportant(myEnum)
    }
}
```

There is no direct reference to `myCase`, so it is reasonable to expect it _might_ no longer be needed. However, if it were removed, `somethingImportant` would never be called when `someFunction` is passed `"myCase"`.

## Assign-only properties

Properties that are assigned but never read are reported as `assignOnlyProperty`, with the message `Assign-only property 'name' is assigned, but never used`.

Before:

```swift
class MyClass {
    // 'assignOnlyProperty' is assigned, but never used
    var assignOnlyProperty: String

    init(value: String) {
        self.assignOnlyProperty = value
    }
}
```

After:

```swift
class MyClass {
    init(value: String) {}
}
```

Sometimes this is intended, for example a property that keeps an object alive. You then have a few options:

- Retain individual properties with [comment commands](comment-commands.md).
- Retain all assign-only properties of some types with [`--retain-assign-only-property-types`](options.md). The types must match their exact use in the property declaration (without the optional question mark), e.g. `String`, `[String]`, `Set<String>`. Periphery cannot resolve inferred property types, so you may need to add explicit type annotations to your properties.
- Disable the analysis entirely with [`--retain-assign-only-properties`](options.md).

```swift
final class Session {
    // periphery:ignore - keeps the observer alive
    var observer: NSObjectProtocol
}
```

## Unassigned optional properties

Opt-in: [`--enable-unassigned-optional-analysis`](options.md), key `enable_unassigned_optional_analysis: true`.

The symmetric case of assign-only properties: optional properties that are read but never assigned, and are therefore always `nil`. Results use the `unassignedOptionalProperty` kind, with the message `Optional property 'someVar' is never assigned (always nil)`.

Before:

```swift
class MyClass {
    // Optional property 'someVar' is never assigned
    var someVar: Int?

    func someFunc() {
        print(someVar)
    }
}
```

After:

```swift
class MyClass {
    func someFunc() {
        print(nil as Int?)
    }
}
```

Only stored `var` properties declared with an optional type (`T?`, `T!`, `Optional<T>`) and no initial value other than `nil` are considered. Writes are taken from the index: assignments, `self.x = …` in closures, `inout` arguments, and a writable key path used directly as `object[keyPath: \.name] = …`. A property assigned anywhere is not reported.

Properties that may be assigned in ways the index does not record are never reported:

- properties referenced by a key path that is stored or passed on (`\.name` as an argument or in a variable, e.g. `assign(to:on:)`), as it may be written through;
- properties with an attribute (`@IBOutlet`, `@NSManaged`, `@objc`, property wrappers…);
- `weak`, `unowned`, `dynamic`, `lazy` or `override` properties;
- Objective-C accessible properties;
- properties of types conforming to `Codable`/`Decodable` or `NSCoding`;
- protocol requirements, and retained properties (including [comment commands](comment-commands.md)).

Properties of structs with a synthesized memberwise initializer are considered assigned by it.

## Redundant public accessibility

Declarations marked `public` that are not referenced from outside their home module have redundant public accessibility: the `public` modifier can be removed. The result is `redundantPublicAccessibility`, with the message `Redundant public accessibility for function 'f' (not used outside of MyModule)`. Removing it has a couple of benefits:

- It reduces the public surface area of your modules.
- In [Whole Module Compilation](https://github.com/swiftlang/swift/blob/main/docs/OptimizationTips.rst#whole-module-optimizations-wmo) mode, Swift can infer `final` by [automatically discovering](https://github.com/swiftlang/swift/blob/main/docs/OptimizationTips.rst#advice-if-wmo-is-enabled-use-internal-when-a-declaration-does-not-need-to-be-accessed-outside-of-module) all potentially overriding declarations. `final` classes are [better optimized](https://github.com/swiftlang/swift/blob/main/docs/OptimizationTips.rst#advice-use-final-when-you-know-the-declaration-does-not-need-to-be-overridden) by the compiler.

Before:

```swift
// In module Core, used only inside Core
public func normalize(_ s: String) -> String { // redundant
    s.lowercased()
}
```

After:

```swift
func normalize(_ s: String) -> String {
    s.lowercased()
}
```

This analysis can be disabled with [`--disable-redundant-public-analysis`](options.md).

### Public members

By default, the explicit `public` members of a `public` type or extension that is itself referenced from outside its module are not checked, since it is common to publish a set of members before they are all used. The opt-in [`--enable-redundant-public-members`](options.md) (`enable_redundant_public_members: true`) reports those members too: a member explicitly marked `public` (methods, initializers, properties, subscripts, nested types) that is not referenced from outside its module has redundant public accessibility, following the same rules as top-level declarations (references from files that `@testable import` the module do not count). Members of `open` classes are checked too.

```swift
public struct Formatter {
    public init() {}
    // reported with --enable-redundant-public-members
    public func debugDump() {}
}
```

The following members are never reported, because their accessibility is required or their use cannot be observed:

- `open` members, overrides and `required` initializers.
- Protocol requirement implementations, including those of external protocols (`Equatable`, `CustomStringConvertible`, `Codable`…), as recorded by the index.
- `@inlinable` and `@usableFromInline` members, and members referenced from a public `@inlinable` function.
- Members of `@propertyWrapper`, `@resultBuilder` and `@dynamicMemberLookup` types.
- Implicit members (synthesized `Codable` conformance, memberwise initializers), `enum` cases, type aliases and associated types.
- Members whose type appears in another public declaration's signature.

Members that are implicitly public because their extension is marked `public` (`public extension T { func f() }`) are not reported: the modifier to remove is the extension's.

## Open and final

Opt-in: [`--enable-open-final-analysis`](options.md), key `enable_open_final_analysis: true`.

This analysis reports two kinds of results:

- `redundantOpenAccessibility`: a class or member marked `open` that is never subclassed or overridden outside its home module, so it could be `public`. An `open` member of a class that is not itself `open` is always reported, as it cannot be overridden outside the module.
- `missingFinal`: a `public` or `internal` class that is never subclassed, or a member that is never overridden, so it could be `final`. Members of a class reported as a whole are not reported again, and constants, initializers, static members, actors and declarations already `final` are ignored. Objective-C accessible declarations are ignored with `--retain-objc-accessible`, as are `dynamic` members.

Before:

```swift
// Class 'Renderer' is open but never subclassed
// outside its module
open class Renderer {
    open func draw() {}
}

class Cache { // Class 'Cache' could be final
    func clear() {}
}
```

After:

```swift
public class Renderer {
    public func draw() {}
}

final class Cache {
    func clear() {}
}
```

Subclasses and overrides are read from the index store, which only describes the scanned modules. A subclass or override declared by an unscanned client module cannot be observed, therefore `redundantOpenAccessibility` is only reliable when every module that uses the `open` declarations is scanned, and it is skipped entirely with `--retain-public`. Subclasses and overrides declared in files that `@testable import` the home module do not count as being outside of it, as they only need `public` accessibility.

Either kind can be excluded with `report_exclude`, e.g. `**/Generated/**:missingFinal`.

## Redundant access levels

Opt-in: [`--enable-redundant-access-level-analysis`](options.md), key `enable_redundant_access_level_analysis: true`.

This analysis reports `redundantAccessLevel` results: explicit access modifiers identical to the access level the declaration would get without them, i.e. the default of its enclosing context. Removing such a modifier does not change the access level of the declaration. The message names the redundant modifier and the context it repeats, e.g. `Redundant internal access level for function 'load' (already the default at the top level)`.

Before:

```swift
internal func load() {} // redundant internal

fileprivate struct Token {
    fileprivate let raw: String // redundant fileprivate
}
```

After:

```swift
func load() {}

fileprivate struct Token {
    let raw: String
}
```

| Declaration | Context | Reported |
|-------------|---------|----------|
| `internal` declaration or extension | top level | yes |
| `fileprivate` or `private` declaration | top level | no (no enclosing modifier; both mean file scope) |
| `internal` member | `open`, `public` or `internal` type (explicit or implicit) | yes |
| `public` member | `public` or `open` type | no (members of a `public` type default to `internal`) |
| `private` or `fileprivate` member | `internal` type | no (narrower than the default) |
| `fileprivate` member | `private` or `fileprivate` top-level type, or a type nested in one without modifier | yes |
| `private` member | `private` or `fileprivate` type | no (restricts access to the type's declarations, narrower than file scope) |
| any member | `private` nested type | no (its members default to the enclosing scope, which no modifier expresses) |
| member with the extension's modifier (`public`, `internal`, `fileprivate`, `private`) | extension with that modifier | yes |
| `fileprivate` member | `private` extension | yes (members of a `private` extension are `fileprivate`) |
| `private` member | `fileprivate` extension | no (narrower than the default) |
| `internal` member | `public` extension | no |
| member | extension without modifier | like a member of the extended type; extensions of external types are treated like extensions of a `public` type |
| `open` declaration or member | any | never (see [Open and final](#open-and-final)) |
| setter modifier (`private(set)`, `internal(set)`…) | any | never; only the getter modifier (`public` in `internal(set) public var`) is checked |
| protocol requirement, `enum` case | any | never (they cannot carry an access modifier) |
| member of a `package` type or extension | any | never (the `package` access level is not modelled) |

A member of a `private` extension marked `private` is reported although, strictly, it stays visible to the extended type's declarations in the file only: the extension already confines it to the file, which is the intended scope in practice. Results of unused declarations are not repeated, and results can be excluded with `report_exclude`, e.g. `**/Generated/**:redundantAccessLevel`.

## Empty extensions

Opt-in: [`--enable-empty-extension-analysis`](options.md), key `enable_empty_extension_analysis: true`.

This analysis reports `emptyExtension` results: extensions that declare neither a member nor a conformance, such as `extension Foo {}`. Removing them does not change the program. The message reads `Empty extension of 'Foo'` and the JSON `kind` is `extension`.

Before:

```swift
struct Foo {}

extension Foo {} // Empty extension of 'Foo'

extension Foo {
    // TODO: helpers
}
```

After:

```swift
struct Foo {}
```

| Extension | Reported |
|-----------|----------|
| `extension Foo {}`, with or without a `where` clause | yes |
| body containing only comments | yes |
| body containing only `#if` blocks whose clauses are all empty | yes |
| `@available` attribute only | yes |
| conformance (`extension Foo: Bar {}`), even with an empty body | never |
| at least one member, including in one clause of an `#if` block | never |
| any other attribute (an attached macro can add members or conformances) | never |
| preceded by `// periphery:ignore`, in a file with `// periphery:ignore:all`, or in a file matched by `retain_files` | never |

The index store has no record of an extension without members or conformances, so this analysis reads the syntax of the indexed source files instead. As a consequence, an extension is judged on its source text only: the members a macro expansion or another `#if` configuration would produce are unknown, and `// periphery:ignore` is the way to keep an extension that is empty on purpose. Results can be excluded with `report_exclude`, e.g. `**/Generated/**:emptyExtension`.

## Unused imports

Periphery reports imports of scanned modules that a file does not use, as `unused` results of kind `module`. The analysis can be turned off with [`--disable-unused-import-analysis`](options.md) (`disable_unused_import_analysis: true`), and modules kept with [`--retain-unused-imported-modules`](options.md) (`retain_unused_imported_modules`).

Before:

```swift
import CoreKit
import NetworkKit // Unused import 'NetworkKit'

let store = CoreKit.Store()
```

After:

```swift
import CoreKit

let store = CoreKit.Store()
```

Periphery can only detect unused imports of targets it has scanned. It cannot detect unused imports of other targets, because their Swift source files are unavailable and uses of `@_exported` cannot be observed. `@_exported` changes the public interface of a target, so that the declarations it exports are no longer necessarily declared by the imported target. For example, `Foundation` exports `Dispatch`, among others: if a file imports `Foundation` and references `DispatchQueue` but no other declaration of `Foundation`, the `Foundation` import cannot be removed, as it would also make `DispatchQueue` unavailable. To avoid false positives, Periphery therefore only detects unused imports of the targets it has scanned, unless system imports are enabled.

### System framework imports

Opt-in: [`--enable-unused-system-imports`](options.md), key `enable_unused_system_imports: true` (experimental).

By default, imports of system frameworks (`Foundation`, `UIKit`, `SwiftUI`, `Combine`, …) are not analysed. This option extends the analysis to them, using the system modules that the compiler indexes alongside your code (the `isSystem` units of the index store):

- The module declaring each referenced system declaration is read from the index store records of the system modules, and from the module name mangled into Swift USRs (`s:10Foundation3URLV`).
- Every module a system module depends on in the index store is treated as possibly re-exported by it, along with a short list of known re-exports (`Foundation` exports `Dispatch`, `Darwin`, `CoreFoundation` and `ObjectiveC`; `UIKit` and `AppKit` export `Foundation`; `SwiftUI` exports `SwiftUICore`; `Cocoa` exports `AppKit`, `Foundation` and `CoreData`). An import is therefore not reported when another imported framework may provide it, nor when the file uses a module the import may re-export: importing both `UIKit` and `Foundation` and using only `URL` reports neither.
- A file referencing any declaration whose module cannot be determined has none of its system imports analysed.
- System imports are only analysed when the index store contains the system modules. A store built without them (for example with `-index-ignore-system-modules`) reports no system import.

Before:

```swift
import Combine // Unused import 'Combine'
import Foundation

let url = URL(string: "https://example.com")
```

After:

```swift
import Foundation

let url = URL(string: "https://example.com")
```

Limitations: uses that leave no reference in the index store are invisible, such as `@objc` or `dynamic` without any other Objective-C runtime reference, so a file whose only use of `Foundation` is an `@objc` attribute is reported. Use `// periphery:ignore` on the import, or `retain_unused_imported_modules`, for such cases.

### Mixed Swift and Objective-C targets

Periphery will likely produce false positives for targets with mixed Swift and Objective-C, as it cannot scan the Objective-C files. For projects with a significant amount of Objective-C, disable unused import detection with `--disable-unused-import-analysis` (`disable_unused_import_analysis: true`), or exclude the mixed language targets from the results (see [Excluding results](excluding-files.md#excluding-results)).

```yaml
disable_unused_import_analysis: true
```

See also [Platform conditionals](framework-conventions.md#platform-conditionals), which keeps the imports of modules used only on another platform.

## Superfluous ignore comments

Enabled by default; [`--superfluous-ignore-comments`](options.md) (`superfluous_ignore_comments`, default `true`) controls it, and `--no-superfluous-ignore-comments` turns it off.

An ignore comment on a declaration that is in fact referenced ignores nothing. It is reported as `superfluousIgnoreCommand`, with the message `Superfluous ignore comment for class 'Theme' (declaration is referenced and should not be ignored)`, so that ignore comments do not outlive the reason they were added.

With the report of [test-only declarations](#test-only-declarations), only the uses by the app count for a declaration outside the test targets: an ignore comment on a declaration that only test code uses is not superfluous, as the declaration would be reported as `testOnly` without it.

Before:

```swift
// periphery:ignore
final class Theme {} // superfluous: Theme is used below

let theme = Theme()
```

After:

```swift
final class Theme {}

let theme = Theme()
```

## Unused localized strings

Enabled by default; [`--disable-unused-localized-string-analysis`](options.md) (`disable_unused_localized_string_analysis: true`) turns it off.

Periphery identifies unused keys of String Catalog (`.xcstrings`) files, reported as `unused` results of kind `localized_string`. Catalogues are discovered from Xcode target resources (including synchronized folders), SwiftPM target `resources` and the `xcstrings` key of a generic project configuration (see [Getting started](getting-started.md)).

Before, with a catalogue that holds `welcome.title` and `welcome.subtitle`:

```swift
// Localizable.xcstrings: "welcome.subtitle" is unused
Text("welcome.title")
```

After, the `welcome.subtitle` key is removed from the catalogue, or put back to use:

```swift
Text("welcome.title")
Text("welcome.subtitle")
```

[`periphery fix`](fix.md) removes the unused keys from the catalogues for you, see [Fixing unused keys and imports](fix.md).

### How a key is found

A key is considered used when a static string literal with the same value is:

- Passed to a parameter of type `LocalizedStringKey`, `LocalizedStringResource`, `String.LocalizationValue`, `DisplayRepresentation` or `IntentDescription` (including optionals, arrays and variadics). The parameter type is resolved from the index store, so this covers SwiftUI initializers and modifiers (`Text`, `Button`, `Label`, `Toggle`, `Section`, `navigationTitle`, ...), `String(localized:)`, as well as your own functions and initializers. A literal passed to a plain `String` parameter (e.g. `Label("title", systemImage: "star")`'s `systemImage`) is not considered a key.
- Passed to `NSLocalizedString`, `Bundle.localizedString(forKey:)`, `LocalizedStringKey(_:)`, `LocalizedStringResource(_:)` or `Text(_:)`, matched by name.
- Assigned to, returned from, or used as the default value of a declaration annotated with one of the types above (e.g. `static let title: LocalizedStringResource = "key"`). Returned literals include the branches of `switch` and `if` statements or expressions, ternaries and closures of a function, computed property or closure whose return type is one of the types above. Elements of tuple, array and dictionary literals are matched against the element types of the declaration (e.g. only `"title"` in `let item: (LocalizedStringKey, String) = ("title", "star")`).

An interpolated literal is matched to the format key Foundation derives from it: `Text("Hello \(name)")` uses the key `Hello %@`. Since the type of the interpolated value is not known, each format specifier is treated as a wildcard, so the catalogue keys `Hello %@`, `Hello %lld` and `Hello %1$lf` are all considered used. A literal `%` in an interpolated literal is escaped as `%%`, as Foundation does. App Intents names the parameters instead and escapes nothing: `Summary("Open \(\.$file)")` uses the key `Open ${file}`.

Any other literal is a key when the index store records its conversion to one of the types above, which covers the calls whose signature does not give the parameter type: a closure, an enum case constructor, a generic parameter (e.g. a `Dictionary` keyed by a `Hashable` `LocalizedStringResource`) or a trailing closure that may go to several parameters. A literal without such a conversion is not a key. When the index store cannot tell, the literals passed to such a call are conservatively considered keys: on Linux, when the file has no index store record or its index may be outdated (the file was modified after it was indexed, or changed since `--index-built-from`), in the arguments of a freestanding macro (e.g. `#Preview`) and in a declaration with an attribute that may be an attached macro rewriting its code (any attribute other than the built-in ones, `@Entry`, `@Observable`, `@ObservationIgnored` and `@ViewBuilder`), in an `#if` clause when the callee is not recorded (e.g. code for another platform), and for an Objective-C method. Ternaries, tuple, array and dictionary literals, `if`/`switch` expressions and closure bodies are looked through.

### Generated symbols

Keys referenced through the symbols Xcode 26+ generates for a catalogue (`STRING_CATALOG_GENERATE_SYMBOLS`, e.g. `Text(.settingsTitle)` or `String(localized: .itemCount(3))`) are detected: Periphery reads the generated `GeneratedStringSymbols_<Table>.swift` files (even inside `index_exclude` build directories) to map each symbol to its key, and a key is used when its symbol is referenced. Sometimes Periphery cannot match a symbol to its key, for example after someone deletes the generated file. Periphery then prints a warning and retains every key of the module that generates the symbol. With `--no-retain-runtime-localized-keys`, it retains only the keys that a string literal uses.

### Keys built at runtime

A key built at runtime and passed to `NSLocalizedString`, `Bundle.localizedString(forKey:)`, `LocalizedStringKey(_:)`, `LocalizedStringResource(_:)` or `String.LocalizationValue(_:)` (a variable, a concatenation, an interpolation passed to a plain `String` key, or a ternary with a non-literal branch) cannot be matched to a catalogue key. Instead of reporting the keys it may look up, Periphery retains the catalogue keys starting with its literal prefix: `NSLocalizedString("settings." + name, comment: "")` and `NSLocalizedString("settings.\(name)", comment: "")` retain `settings.*`. With `bundle: .module` (or `Bundle.module.localizedString(forKey:)`), Periphery applies this rule only to the catalogues of the calling module. Without a bundle, or with `Bundle.main`, it leaves out the catalogues that a Swift package target declares as resources, because SwiftPM copies them to a separate bundle. With any other bundle, it applies the rule to every catalogue. The targets of the Swift package or Xcode project determine which module owns a catalogue. Other project types do not give an owner, so Periphery compares their catalogues with the runtime keys of every module. `--verbose` lists each runtime key call site.

A key without a literal prefix (e.g. a central helper such as `String(localized: String.LocalizationValue(key))`) may be any key. Periphery retains every key of the catalogues that such a lookup searches, and prints a warning. Unused keys in those catalogues stay hidden.

Use [`--no-retain-runtime-localized-keys`](options.md) (`retain_runtime_localized_keys: false`) to report more keys. Periphery then retains only the keys that equal a string literal in the file of the lookup, and prints a warning for each call site. It may report keys that the lookup uses, so declare those with `localized_string_key_patterns`.

### Excluding catalogues

Catalogues matching the [`--localized-string-catalog-exclude`](options.md) globs (`localized_string_catalog_exclude`) are not analysed. By default `**/InfoPlist.xcstrings` and `**/AppShortcuts.xcstrings` are excluded, since their keys are consumed by the system rather than referenced from Swift source. The catalog of a storyboard or XIB, with its name, in its folder or next to its `.lproj` folder (`Main.xcstrings` next to `Main.storyboard` or `Base.lproj/Main.storyboard`), is not analysed either, since Interface Builder reads its keys. Only Swift source counts as a use: a key read only by Objective-C, Interface Builder or code that is not scanned is reported unused, so declare it with `localized_string_key_patterns` or exclude its catalog. Setting the option replaces the default list, so include these patterns if you add your own:

```yaml
localized_string_catalog_exclude:
  - "**/InfoPlist.xcstrings"
  - "**/AppShortcuts.xcstrings"
  - "**/DefaultCategories.xcstrings"
```

### Key patterns

Keys built at runtime (e.g. `String(localized: String.LocalizationValue("quickChat.\(id)"))`) can be declared with [`--localized-string-key-patterns`](options.md) (`localized_string_key_patterns`). Each pattern is either a glob, where `*` matches any characters and `?` a single character, line breaks included, or a regular expression between slashes, where `.` keeps its standard meaning and does not match a line break (use `[\s\S]` for that). Patterns must match the whole key, and catalogue keys matching any of them are considered used:

```yaml
localized_string_key_patterns:
  - "quickChat.*"
  - '/^tier\.(gold|silver|bronze)\.label$/'
```

### Literal matching

Codebases that pass keys around as plain `String` values (e.g. `titleKey: String`, a `switch` returning a `String` key, tuples) can enable [`--localized-string-key-literal-match`](options.md) (`localized_string_key_literal_match: true`, disabled by default). Any string literal in the source whose value, after decoding escapes, equals a catalogue key then marks that key as used, whatever its type or position. Literals with interpolation are not considered, and test targets are skipped when `--exclude-tests` is set.

> [!WARNING]
> Matching is by value only, so an incidental literal (e.g. `"title"`, `"OK"`) that happens to equal a dead key hides it. Prefer typing keys as `LocalizedStringResource` (or `LocalizedStringKey`), which Periphery detects precisely, and reserve this option for code that cannot be migrated.

> [!NOTE]
> Apart from generated symbols, only string literals are detected, and keys are matched regardless of the `table:`/`bundle:` arguments. Keys passed around as values (e.g. `String(localized: value)` where `value` is a `String.LocalizationValue` built elsewhere) are only detected where the value is created from a literal. Declare keys used only through such values with `localized_string_key_patterns`, keep them in a dedicated catalogue excluded with `localized_string_catalog_exclude`, or, where possible, refactor dynamic keys to use conditional expressions with static literals:
>
> ```swift
> var message: String {
>     if condition {
>         String(localized: "message_success")
>     } else {
>         String(localized: "message_failure")
>     }
> }
> ```

## Asset catalog colors

Opt-in: [`--detect-unused-asset-catalog-colors`](options.md), key `detect_unused_asset_catalog_colors: true`.

Xcode generates a Swift symbol for each color of an asset catalog (`ColorResource.accent`, `Color.accent`, `UIColor.accent`, ...) in a `GeneratedAssetSymbols.swift` file under DerivedData, which the default `--index-exclude` patterns exclude. This option indexes these files despite `--index-exclude` and reports the colors that are never used.

A color is used when any of its generated symbols is used, or when its name is referenced as a string: a string literal in the scanned Swift sources (e.g. `Color("Brand")` or `UIColor(named: "Brand")`), a named color of an Interface Builder file, or the global accent color (the `ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME` build setting of Xcode projects, `AccentColor` when no build setting names it).

An unused color is reported once as `unusedAssetCatalogColor`, with its asset name and the `.colorset` directories found in the `*.xcassets` catalogs under the project directory (no path is given when none declares it). Every other declaration of the generated file is retained, and the file is left out of unused import analysis. Results are located in the generated file under DerivedData; the `.colorset` paths point to the asset to remove.

Before, with `Brand.colorset` and `Legacy.colorset` in `Assets.xcassets`:

```swift
// Unused asset catalog color 'Legacy'
// (Assets.xcassets/Legacy.colorset)
let tint = Color(.brand)
```

After, `Legacy.colorset` is removed from the catalog:

```swift
let tint = Color(.brand)
```

To skip these results, use `--report-exclude "**/GeneratedAssetSymbols.swift:unusedAssetCatalogColor"`.

## Asset catalog images

Opt-in: [`--detect-unused-asset-catalog-images`](options.md), key `detect_unused_asset_catalog_images: true`.

Images are detected the same way as colors, independently of them: Xcode generates `ImageResource.logo` and the `UIImage.logo` and `NSImage.logo` accessors for each image and symbol image of an asset catalog. An image is used when any of its generated symbols is used (e.g. `Image(.logo)` or `UIImage.logo`), or when its name is referenced as a string: a string literal in the scanned Swift sources (e.g. `Image("Logo")`, `UIImage(named: "Logo")` or `NSImage(named: "Logo")`), an image of an Interface Builder file (`image`, `backgroundImage`, `selectedImage`, ... attributes and `<image name="Logo">` resources), or an Info.plist value of `UILaunchScreen`'s `UIImageName`, `UIApplicationShortcutItemIconFile` or `CFBundleIconName`. App icon sets (`.appiconset`) have no generated symbol and are never reported.

An unused image is reported once as `unusedAssetCatalogImage`, with its asset name and the `.imageset` or `.symbolset` directories found in the `*.xcassets` catalogs under the project directory.

Before:

```swift
// Unused asset catalog image 'OldBanner'
// (Assets.xcassets/OldBanner.imageset)
Image(.logo)
```

After, `OldBanner.imageset` is removed from the catalog:

```swift
Image(.logo)
```

To skip these results, use `--report-exclude "**/GeneratedAssetSymbols.swift:unusedAssetCatalogImage"`.

Limits: an image loaded with a name built at runtime (e.g. `UIImage(named: "flag-\(code)")`), or referenced only from a file that is not scanned (a widget or app extension target outside the scanned schemes, a storyboard or Info.plist that the project driver does not collect, a SwiftPM resource bundle without generated symbols), is reported as unused. Scan every target that uses the catalog, or exclude these results with `--report-exclude`.

## Metal functions

Opt-in: [`--detect-unused-metal-functions`](options.md), key `detect_unused_metal_functions: true`.

Periphery reads the `.metal` files under the project root that `--index-exclude` does not exclude (hidden directories, `*.build`, `DerivedData`, `SourcePackages`, `Pods`, `Carthage` and `node_modules` are not searched) and finds the functions the app looks up by name: those qualified with `kernel`, `vertex` or `fragment`, or attributed with `[[visible]]`, `[[stitchable]]`, `[[mesh]]`, `[[object]]` or `[[intersection(...)]]` (named by their `[[host_name("...")]]` when they have one). Plain helper functions are never reported.

A function is used when a Swift string literal names it as the `name:` argument of `makeFunction(name:)` (and its `constantValues:` variants) or of `MTLFunctionStitchingFunctionNode(name:)`, or is assigned to `MTLFunctionDescriptor.name`. SwiftUI lookups through `ShaderLibrary` count too: a dynamic member (`ShaderLibrary.default.ripple(...)`, `ShaderLibrary.bundle(.module).ripple`, `ShaderLibrary.ripple`, or `library.ripple` on a library held by a variable, a property, a parameter or a function result), the `[dynamicMember:]` subscript and the `name:` argument of `ShaderFunction(library:name:)`. With [`--retain-public`](options.md), the `[[stitchable]]` and `[[visible]]` functions are public API that a client of the library looks up by name, so they are retained. Two result kinds are reported:

- `unused` with the kind `metal_function`: a Metal function that no Swift literal names, located in its `.metal` file.
- `missingMetalFunction`: a Swift literal naming a Metal function that no `.metal` file declares, located at the literal (`Metal function 'blurr' not found in any .metal file`).

Before:

```swift
// Shaders.metal declares kernel functions
// 'blur' and 'sharpen'; 'sharpen' is unused.
let blur = library.makeFunction(name: "blurr")
// Metal function 'blurr' not found in any .metal file
```

After, the typo is fixed and `sharpen` is removed from `Shaders.metal`:

```swift
let blur = library.makeFunction(name: "blur")
```

A name that is not a plain string literal (a variable, an interpolation) may name any function, so it retains every Metal function. The reader is lightweight, it does not compile the shaders: functions of `#if` blocks are known but never reported, and when a macro may declare functions, no `missingMetalFunction` is reported. No `missingMetalFunction` is reported either when the project has no `.metal` file.

A library that is not built from the project's `.metal` files may declare any function, so as soon as a Swift source creates one, no `missingMetalFunction` is reported at all (the `unused` results are unchanged). The calls that count are `makeLibrary(source:)` (with or without `options:`), `makeLibrary(URL:)`, `makeLibrary(filepath:)`, `makeLibrary(data:)`, `makeLibrary(stitchedDescriptor:)`, `makeBinaryArchive(` and any use of `MTLBinaryArchive`; `makeLibrary()` and `makeDefaultLibrary()` read the compiled project library and do not. `--verbose` prints the first such call and says why literals naming unknown functions are left out.

Known limits: functions declared in `.h` headers or inside C++ namespaces are not read, so a literal naming one is reported as not found, unless a library created at run time is present.

## Test-only declarations

Since 3.29.0.

Opt-in: [`--report-test-only`](options.md), key `report_test_only: true`.

A declaration of the app that only test code uses is not unused: the tests reach it, so it is never reported as `unused`. It still costs what dead code costs, as the app never runs it. With the option, Periphery walks the graph a second time from the roots outside the test targets only, ignoring every reference written in a test file, and reports the declarations the first walk reached and the second did not as `testOnly`, with the message `Test-only struct 'LegacyBadge' is used only by tests`.

Only the entry of each test-only chain is reported: a test-only declaration that another test-only declaration of the app contains or references is a link of that declaration's chain, and so are the witnesses of a test-only protocol requirement. Deleting the entry with its tests leaves its links unused, and the next scan reports them. Excluding an entry with `report_exclude` or an ignore comment hides its chain too. `--explain` on a link says that it is test-only and names the entry it is reported on.

The second walk also starts from the retained declarations of the app and from every declaration named in an `#if` clause of the app that the build did not compile, whatever the condition, along with the initializers of a named type: the index has no reference from such a clause (`#if !DEBUG`, the `#else` of `#if DEBUG`, a custom flag), so a declaration the tests call and the app calls only there is not reported. A clause counts as compiled when the index has a reference written in it, outside its nested `#if` blocks. Its code is then checked like the code outside `#if`, and each nested block is judged in the same way.

A declaration that [platform conditional retention](framework-conventions.md#platform-conditionals) keeps only because a platform conditional block of a test file writes its name is retained for the tests alone: the second walk does not start from it, so it is reported when the app does not use it otherwise. When a file of the app writes its name too, it is a root of the second walk. `--explain` names the files that write it.

The same goes for a [String Catalog key](#unused-localized-strings) that only test files use, and for a [Metal function](#metal-functions) that only test files name: retained for the tests alone, each is reported as `testOnly` unless a file of the app uses the key or names the function too. A key of a catalogue that belongs to a test target only is test code, never reported.

With [synthesized uses](framework-conventions.md#synthesized-uses), the stored properties of a value that only test files describe through reflection (`print`, string interpolation, `dump`, ...) are retained for the tests alone too: each is reported as `testOnly` unless a file of the app describes a value of its type or uses the property otherwise.

The members the compiler generates for a type, such as a memberwise initializer, are reached with their type rather than from the retained declarations: when only tests use a type, the declarations that only its generated members reference are links of its chain. With [asset catalog colors](#asset-catalog-colors) or [images](#asset-catalog-images), the generated symbols of an asset are grouped as they are for unused assets: a symbol only tests use is not reported when the app uses another symbol of the asset or loads it by name. An asset that only test files load by name, with a string literal, is reported as `testOnly` on its resource symbol (e.g. `ColorResource.brand`), unless the app uses one of its symbols or loads it by name too; the names of Interface Builder files, Info.plist files and the accent color build setting count as uses by the app.

A typical case is a view that the app no longer shows, kept alive by its snapshot tests alone:

```swift
// App target: no screen shows LegacyBadge any more.
struct LegacyBadge: View {
    var body: some View { Text("New") }
}

// Test target
func testLegacyBadge() {
    assertSnapshot(of: LegacyBadge())
}
// Test-only struct 'LegacyBadge' is used only by tests
```

Delete the view with its snapshot test, or use it in the app again.

An Xcode project that depends on a local Swift package (added with "Add Local..." in Xcode, an `XCLocalSwiftPackageReference` of the project file) is scanned with the package:

- The Xcode build compiles the targets of the package that the app uses, but not its test targets, which `swift test` runs: with the option, Periphery also reads the units of those test targets from the SwiftPM index store of the package, in its `.build` folder, so a declaration of the package that only its tests use is reported too. Unless the scan skips the build, it builds them first with `swift build --build-tests` in the package directory; when it skips the build, it reads the index store `swift test` or `swift build --build-tests` left there. A package whose tests cannot be built or have no index store is named in a warning, and the uses in its test targets are not scanned. With `--exclude-tests`, the package tests are left out like the others. The other targets of the package that no scheme builds, such as a command-line tool, are read from the same index store for their uses of the package, which count as uses by the app; nothing located in them is reported. The test files of the package keep the results the files of an Xcode test target have: an unused declaration in them is reported as `unused`, as without the option for the test targets the schemes build.
- The consumers of the modules of the package are the targets of the project, all scanned: [`retain_public`](options.md) and `retain_public_modules` still keep the public declarations of the package from being reported as unused, but they no longer make them used by the app. A public declaration of the package that only test code uses, the tests of the package or those of the app, is reported as `testOnly`; one that nothing uses is not.

What is never reported: the code of the test targets, its helpers and fixtures included, is never `testOnly`; it keeps the results it had without the option. A declaration that the app uses as well as the tests, a retained declaration (but one retained for the tests alone) and a declaration kept by the [framework conventions](framework-conventions.md) of the app are not reported either. Without the option, the second walk does not run and the results are unchanged.

Limits:

- Test files are those of the test targets the project driver knows: SwiftPM test targets (with the test discovery and entry point modules SwiftPM generates for them on Linux), the test targets of the Xcode schemes and the `test_targets` of a generic project configuration. A file compiled into both an app target and a test target is not a test file, so its uses count as uses by the app.
- A local package is one the Xcode project references by path: a package referenced only from a workspace, or added to the project as a plain folder reference, is not read, and `retain_public` keeps making its public declarations used by the app. A local package that another, unscanned project also uses has a consumer outside the scan: a public declaration that only this other project and tests use is reported as `testOnly`; exclude it with `report_exclude`.
- With `--exclude-tests` (`exclude_tests`), the test targets are not indexed: nothing is test-only, and the declarations only tests use are reported as `unused`.
- A String Catalog whose target the project driver does not know (the Xcode and generic drivers do not read the target membership of resources), and every `.metal` file, count as files of the app: a key or a Metal function that only a test target declares and uses is reported as `testOnly`.
- A declaration whose name is written in an `#if` clause of the app that the build did not compile is a root of the second walk, even when the clause names another declaration of the same name (`all`, `shared`), so it is not reported, nor what it references. The same goes for a clause in which the index has no reference, and for every `#if` clause of a file that may have changed since it was indexed.
