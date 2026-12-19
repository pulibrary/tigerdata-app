# Login Flow
The flows documented here reflect how a client logs into the tigerdata-app via CAS and Entra
## Cas Login Flow
  ```mermaid
  sequenceDiagram
  %%{init: { 'sequence': {'mirrorActors':false} } }%%
    title Cas Login Flow
    autonumber
    actor user as User
    participant tigerdata as Tigerdata App
    participant mediaflux as Mediaflux
    participant cas as OIT Cas
    user->>tigerdata: Clicks login
    tigerdata-->>cas: redirect for login
    cas-->>tigerdata: redirect with ticket
    tigerdata-->>cas: redirect for mediaflux ticket
    cas-->>tigerdata: redirect with ticket
    tigerdata->>mediaflux: call system.logon
    mediaflux->>tigerdata: return session token
    
  ```

## Entra Login flow

 ```mermaid
  sequenceDiagram
  %%{init: { 'sequence': {'mirrorActors':false} } }%%
    title Entra Login Flow
    autonumber
    actor user as User
    participant tigerdata as Tigerdata App
    participant mediaflux as Mediaflux
    participant entra as Microsoft Entra
    user->>tigerdata: Clicks login
    tigerdata-->>entra: redirect for login
    entra-->>tigerdata: redirect with entity information
    tigerdata->>mediaflux: call authentication.provider.client.logon
    mediaflux->>tigerdata: returns entra url
    tigerdata-->>entra: redirect using mediaflux url
    entra-->>mediaflux: redirect with entity information
    mediaflux-->>tigerdata: redirect with oauth token
    tigerdata->>mediaflux: call system.logon with oauth token
    mediaflux->>tigerdata: return session token
    
  ```
  
## Standard On Behalf Flow
This chart was adapted from [library entra poc](https://github.com/chcalder/library-entra-poc) example.  The standard flow requires that the API is registered in Azure as an api for the application and allows for offline refresh of access tokens.

 ```mermaid
  sequenceDiagram
  %%{init: { 'sequence': {'mirrorActors':false} } }%%
    title Entra Login Flow
    autonumber
    participant B as Browser
    participant E as Microsoft Entra ID
    participant P as Library Portal
    participant A as Patron Record API
    Note over B,A: AFTER (Entra)
    B->>E: OIDC sign-in (scopes: openid … Patron.Read)
    E-->>P: ID token + access token (aud = Patron API) + refresh token
    P->>A: Authorization: Bearer <token, aud = Patron API>
    A->>A: Validate signature, iss, aud, exp, tid check scp / roles
    A->>E: "OBO: grant_type=jwt-bearer, assertion=<incoming token>, scope=Graph"
    E-->>A: access token (aud = Graph, still the user)
```