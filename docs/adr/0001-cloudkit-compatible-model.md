# A CloudKit-compatible data model from the first version

V1 stays on one Mac with no network access, but sync with an iPhone app remains possible later. The SwiftData model therefore follows CloudKit's rules now, to avoid migrating real data for it: no unique constraints, no `deny` delete rules, optional relationships with inverses, and a default or optional value for every attribute.

## Consequences

The app's code, not the database, guarantees that there is exactly one owner and that a person or project with entries is never deleted. All writes go through `Repository`. A unit test checks the schema against the rules above.
