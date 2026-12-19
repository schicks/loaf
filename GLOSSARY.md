# Loaf

A library for building standard "table" queries over CRUD data: a universe of rows, optional extra columns, stackable filters, sorting, keyset pagination and a total count, assembled from small composable modules.

## Language

**Table**:
A module that assembles one **Grain**, zero or more **Attribute Providers** and zero or more **Filters** into a single queryable API.
_Avoid_: Report, view, listing

**Grain**:
The universe of possible rows for a **Table**, with a unique, non-null key identifying each row.
_Avoid_: Base table, source, entity

**Attribute Provider**:
A source that can be left-joined to the **Grain** by key to contribute named **Attributes**, at most one row per grain key.
_Avoid_: Join, column provider, enricher

**Attribute**:
A named column of a **Table**, coming from the **Grain** or an **Attribute Provider**, that can be displayed, sorted by, or both.
_Avoid_: Field, column

**Filter**:
A named predicate that eliminates **Grain** rows not matching a value, and may also offer **Facets**.
_Avoid_: Scope, condition, where clause

**Facet**:
A possible choice a **Filter** offers for its value, with a label and a count of matching rows under the rest of the **Request**.
_Avoid_: Option, bucket, aggregation

**Request**:
The complete description of what a caller wants from a **Table**: selected **Attributes**, **Filter** values, sort order, page size and **Cursor**.
_Avoid_: Params, query (as a noun for the input)

**Context**:
Caller-supplied information (such as tenant or current user) passed to the **Grain**, **Attribute Providers** and **Filters** to scope what they return.
_Avoid_: Scope, actor

**Page**:
The result of running a **Request**: rows, the total count, and **Cursors** for adjacent pages.
_Avoid_: Result set, response

**Multigrain**:
A **Table**-like module that unions several **Members** over a shared set of **Attributes** and **Filters**, so rows of different **Grains** read as one sorted list (a timeline, say). Members may also have **Detail Attributes** of their own. It declares the default sort, which must fit within the shared **Attributes**.
_Avoid_: Union, combined table, timeline

**Member**:
A **Table** taking part in a **Multigrain**; its rows appear under its **Tag**.
_Avoid_: Branch, source

**Tag**:
The atom naming a **Member**. Combined with a **Grain** key it forms a row id that is unique across the whole **Multigrain**.
_Avoid_: Type (as the name of the atom), discriminator

**Detail Attribute**:
An **Attribute** that only some **Members** of a **Multigrain** have, because their rows do not share its shape (a refund's approver, say). It can be selected but not sorted or filtered by, and only rows of Members that have it carry it.
_Avoid_: Detail, extra column, member attribute, metadata

**Type Attribute**:
The **Multigrain**'s own **Attribute**, whose value is each row's **Tag**. It sorts by **Member** order and has a **Filter** of the same name, which also offers a **Facet**: the only one a **Multigrain** has.
_Avoid_: Type column, source column

**Cursor**:
An opaque token marking a position in a sorted **Table** from which the next or previous **Page** is taken.
_Avoid_: Offset, page token
