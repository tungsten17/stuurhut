// De twaalf spellen van januari 2027. Elk spel heeft dezelfde vier functies, dus de server hoeft ze niet uit elkaar te houden.
import * as vier from './vier.mjs'
import * as bluf from './bluf.mjs'
import * as memory from './memory.mjs'
import * as hoger from './hogerlager.mjs'
import * as mens from './mens.mjs'
import * as rummi from './rummi.mjs'
import * as letters from './letters.mjs'
import * as code from './codewoorden.mjs'
import * as bom from './bom.mjs'
import * as kamer from './kamer.mjs'
import * as snel from './snel.mjs'
import * as kaart from './waarkaart.mjs'
export const SPEL = { code, kamer, bom, vier, mens, rummi, letters, memory, bluf, snel, kaart, hoger }
export const TEGELS = [['code', '🕵️', 'Codewoorden', 'Eén hint, veel woorden'], ['kamer', '🗝️', 'Ontsnappingskamer', 'Samen eruit komen'], ['bom', '💣', 'Bom onschadelijk', 'Rood of blauw?'], ['vier', '🔴', 'Vier op een rij', 'Ook met een bom'], ['mens', '🐾', 'Kat erger je niet', 'Met jullie eigen katten'], ['rummi', '🔢', 'Cijferstenen', 'Rijtjes en groepjes'], ['letters', '🅰️', 'Woordleggen', 'Letters met punten'], ['memory', '🖼️', 'Memory', 'Posters, recepten, katten'], ['bluf', '🎭', 'Blufdobbelen', 'Liegen mag'], ['snel', '⚡', 'Wie is sneller?', 'Tien proefjes'], ['kaart', '🗺️', 'Waar op de kaart?', 'Ook met Japan'], ['hoger', '↕️', 'Hoger of lager', 'Twaalf keer gokken']]
