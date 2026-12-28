# Stuurhut

iPhone- en iPad-app (iOS 17+) om een Unraid-server te bedienen. Gemaakt voor Unraid 7.4 met API 4.37.

## Installeren
1. Elke wijziging op `main` bouwt automatisch een niet-ondertekende IPA. Die staat bij **Releases → nieuwste**.
2. Installeer `Stuurhut.ipa` met je sideload-app.
3. Maak in Unraid een API-sleutel: **Settings → Management Access → API Keys**, rol **ADMIN**.
4. Vul in de app het thuisadres, het Tailscale-adres en de sleutel in.

## Goed om te weten
- Zet nooit een sleutel of wachtwoord in deze repository.
- De app praat via http met je server. Thuis is dat onversleuteld binnen je eigen netwerk; via Tailscale is het versleuteld.
- Https werkt alleen met een geldig certificaat.
- Terminal, containerconsole en herstarten of uitschakelen lopen via de Unraid-webinterface. Daar log je apart in.
- Een update van een container kan doorlopen op de server nadat de app de verbinding verliest.

## Testen
- Opdrachten controleren: `node tools/check-queries.mjs generated-schema.graphql` (schema uit `unraid/api`).
- Kern testen: `swiftc Stuurhut/Core/*.swift Tests/main.swift -o test && ./test`
