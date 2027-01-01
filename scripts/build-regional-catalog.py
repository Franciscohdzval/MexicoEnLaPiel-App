"""Build the bundled editorial catalog. Regional associations are not exclusive origins."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
# State capitals are map reference points, never restaurant coordinates.
STATES = {
"Aguascalientes": ("Aguascalientes", 21.8818, -102.2916),
"Baja California": ("Mexicali", 32.6245, -115.4523),
"Baja California Sur": ("La Paz", 24.1426, -110.3128),
"Campeche": ("Campeche", 19.8301, -90.5349),
"Chiapas": ("Tuxtla Gutiérrez", 16.7516, -93.1021),
"Chihuahua": ("Chihuahua", 28.6330, -106.0691),
"Ciudad de México": ("Ciudad de México", 19.4326, -99.1332),
"Coahuila": ("Saltillo", 25.4383, -100.9737),
"Colima": ("Colima", 19.2433, -103.7240),
"Durango": ("Durango", 24.0277, -104.6532),
"Guanajuato": ("Guanajuato", 21.0190, -101.2574),
"Guerrero": ("Chilpancingo", 17.5515, -99.5006),
"Hidalgo": ("Pachuca", 20.1011, -98.7591),
"Jalisco": ("Guadalajara", 20.6597, -103.3496),
"Michoacán": ("Morelia", 19.7060, -101.1950),
"Morelos": ("Cuernavaca", 18.9242, -99.2216),
"Nayarit": ("Tepic", 21.5042, -104.8946),
"Nuevo León": ("Monterrey", 25.6866, -100.3161),
"Oaxaca": ("Oaxaca de Juárez", 17.0732, -96.7266),
"Puebla": ("Puebla", 19.0414, -98.2063),
"Querétaro": ("Querétaro", 20.5888, -100.3899),
"Quintana Roo": ("Chetumal", 18.5001, -88.2961),
"San Luis Potosí": ("San Luis Potosí", 22.1565, -100.9855),
"Sinaloa": ("Culiacán", 24.8091, -107.3940),
"Sonora": ("Hermosillo", 29.0729, -110.9559),
"Tabasco": ("Villahermosa", 17.9895, -92.9475),
"Tamaulipas": ("Ciudad Victoria", 23.7369, -99.1411),
"Tlaxcala": ("Tlaxcala", 19.3182, -98.2375),
"Veracruz": ("Xalapa", 19.5438, -96.9102),
"Yucatán": ("Mérida", 20.9674, -89.5926),
"Zacatecas": ("Zacatecas", 22.7709, -102.5832),
"Estado de México": ("Toluca", 19.2826, -99.6557),
}
# id | name | associated states (separated by ;) | tags | cultural note | quick preparation | example comment
FOOD = """
lechon-aguascalientes|Lechón al horno|Aguascalientes|Con carne,Puerco,Tradicional|En Aguascalientes el lechón horneado aparece en mesas de fiesta, con carne suave y piel dorada.|Sazona el cerdo con ajo, sal y pimienta. Hornea hasta que esté bien cocido y dora la piel al final.|Me gustó el contraste entre la piel crujiente y la carne suave.
tacos-pescado|Tacos de pescado estilo Baja|Baja California|Pescado,Con carne,Tradicional|En la costa bajacaliforniana los tacos de pescado se sirven con col, limón y salsas. El pescado capeado es una de sus versiones más conocidas.|Pasa filetes de pescado por una mezcla de harina y agua fría. Fríe hasta que estén cocidos y sirve en tortillas con col y limón.|La col fresca le dio un contraste delicioso al pescado.
almejas-chocolatas|Almejas chocolatas asadas|Baja California Sur|Mariscos,Sin chile,Tradicional|Las almejas chocolatas son parte de la cocina costera sudcaliforniana. Se preparan de distintas maneras, entre ellas al fuego.|Usa almejas de procedencia autorizada. Ábrelas y cocínalas completamente sobre la parrilla con ajo y limón.|El ajo acompañó muy bien el sabor del mar.
pan-cazon|Pan de cazón|Campeche|Pescado,Con carne,Tradicional|El pan de cazón campechano se arma en capas de tortilla, pescado y salsa de tomate. La preparación comparte ingredientes con otras cocinas de la península.|Cocina pescado de origen autorizado y desmenúzalo. Alterna tortillas, frijoles y pescado; baña con salsa de tomate y calienta.|Las capas de tortilla guardaron muy bien la salsa.
cochito-horneado|Cochito horneado|Chiapas|Con carne,Puerco,Picante|En Chiapas el cochito se prepara con un adobo de chile y especias. El horneado lento concentra sus sabores.|Licúa chile guajillo hidratado con ajo y especias. Marina el cerdo y hornéalo hasta que esté completamente cocido.|El adobo tenía un aroma muy rico a especias.
caldillo-carne-seca|Caldillo de carne seca|Chihuahua|Con carne,Res,Picante|La carne seca se conserva y cocina en distintas zonas del norte. En Chihuahua se combina con chile verde y caldo en un caldillo casero.|Hidrata la carne seca y sofríela con cebolla. Añade chile verde asado, tomate y caldo; cocina hasta suavizar.|El chile verde le dio mucho carácter al caldo.
caldo-tlalpeno|Caldo tlalpeño|Ciudad de México;Estado de México|Pollo,Con carne,Picante|El caldo tlalpeño se asocia con Tlalpan y la cocina del centro de México. El chipotle, los garbanzos y el pollo le dan un sabor reconocible.|Cuece pollo con zanahoria y garbanzos. Añade chipotle al gusto y sirve con aguacate y limón.|Una cucharada de chipotle bastó para darle un toque ahumado.
discada|Discada norteña|Coahuila;Chihuahua;Nuevo León|Con carne,Res,Puerco,Picante|La discada reúne carnes y verduras cocinadas en un disco metálico. Es una comida compartida en varias regiones del norte.|Dora por separado carne de res y cerdo. Agrega cebolla, pimiento y tomate; mezcla y cocina completamente antes de servir en tortillas.|Me encantó armar los tacos con todos los ingredientes.
sopitos-colimenses|Sopitos colimenses|Colima|Con carne,Res,Tradicional|Los sopitos de Colima son tortillas pequeñas y gruesas que se sirven con guiso y verduras frescas. Cada familia ajusta las salsas a su gusto.|Forma tortillas pequeñas de masa y cuécelas en comal. Cubre con carne molida cocida, col picada y salsa.|Los sopitos pequeños son ideales para probar varias salsas.
caldillo-durangueño|Caldillo durangueño|Durango|Con carne,Res,Picante|El caldillo durangueño combina carne de res con chiles asados. Su caldo se sirve caliente y suele acompañarse con tortillas.|Dora cubos de res con cebolla. Añade chile poblano asado, tomate y caldo; cocina a fuego lento hasta que la carne esté tierna.|El poblano asado perfumó todo el plato.
enchiladas-mineras|Enchiladas mineras|Guanajuato|Vegetariano,Maíz,Picante|Las enchiladas mineras son emblemáticas de Guanajuato. Su nombre recuerda la tradición minera de la región y se sirven con papa y zanahoria.|Cuece papa y zanahoria en cubos. Pasa tortillas por salsa de chile rojo, dóralas y rellénalas de queso; acompaña con verduras.|Las papas doradas combinaron muy bien con la salsa.
pescado-talla|Pescado a la talla|Guerrero|Pescado,Con carne,Picante|En la costa de Guerrero, especialmente alrededor de Acapulco, el pescado a la talla se abre y cocina a las brasas con adobo.|Abre un pescado limpio y úntalo con chile guajillo, ajo y limón. Asa hasta que la carne esté opaca y se separe fácilmente.|El adobo quedó ahumado sin ocultar el sabor del pescado.
barbacoa-borrego|Barbacoa de borrego|Hidalgo;Estado de México;Puebla;Tlaxcala|Con carne,Tradicional,Sin chile|La barbacoa de borrego se comparte en muchas mesas del centro. La cocción lenta con pencas de maguey forma parte de sus técnicas tradicionales.|Sazona el borrego y envuélvelo en pencas aptas para cocinar. Cocina lentamente hasta que esté tierno y completamente cocido; sirve con consomé.|El consomé fue perfecto para acompañar la barbacoa.
torta-ahogada|Torta ahogada|Jalisco|Con carne,Puerco,Picante|En Guadalajara la torta ahogada se prepara con birote y carnitas, bañados en salsa de tomate. El chile puede servirse aparte para ajustar el picor.|Rellena un birote con carnitas cocidas. Baña con salsa caliente de tomate y ajo; añade salsa de chile al gusto.|El pan conservó su textura incluso con la salsa.
carnitas|Carnitas|Michoacán|Con carne,Puerco,Tradicional|Las carnitas michoacanas se cocinan lentamente y se sirven en tacos o en platos para compartir. La tradición también se disfruta en otras partes de México.|Cocina trozos de cerdo con sal y un poco de agua a fuego lento hasta que estén tiernos. Dora al final y sirve con tortillas, cebolla y limón.|Las partes doradas quedaron estupendas con cebolla y limón.
itacates|Itacates de Tepoztlán|Morelos|Vegetariano,Maíz,Tradicional|Los itacates de Tepoztlán son piezas de masa de maíz, reconocibles por su forma triangular. Se sirven solos o rellenos con diferentes guisos.|Mezcla masa nixtamalizada con sal y queso. Forma triángulos gruesos y cuécelos en comal hasta dorar por ambos lados.|La forma triangular hace que cada bocado tenga un borde crujiente.
pescado-zarandeado|Pescado zarandeado|Nayarit;Sinaloa|Pescado,Con carne,Picante|El pescado zarandeado se relaciona con la cocina de las costas del Pacífico, en particular Nayarit. Se asa abierto y suele llevar un adobo rojizo.|Unta pescado abierto con chile, ajo y limón. Asa a fuego medio hasta que esté bien cocido, volteando con cuidado.|El pescado tomó un sabor muy agradable a las brasas.
cabrito|Cabrito al pastor|Nuevo León|Con carne,Tradicional,Sin chile|El cabrito al pastor se asocia con la cocina de Monterrey. Se asa lentamente y se acompaña con tortillas y salsas.|Sazona el cabrito con sal y asa a fuego indirecto hasta que esté completamente cocido y tierno. Sirve con tortillas calientes.|Las tortillas calientes acompañaron muy bien la carne.
tlayuda|Tlayuda|Oaxaca|Maíz,Con carne,Tradicional|La tlayuda oaxaqueña utiliza una tortilla grande y delgada que se tuesta hasta quedar firme. Lleva frijoles, verduras y, según la versión, quesillo y carne.|Tuesta una tortilla grande, unta frijoles y agrega col, quesillo y tasajo cocido. Calienta hasta fundir el queso.|Me gustó escuchar cómo crujía la tortilla al partirla.
gorditas-migajas|Gorditas de migajas|Querétaro|Con carne,Puerco,Maíz|En Querétaro las gorditas de migajas se rellenan con pequeños trozos de chicharrón prensado. Se acompañan con salsa y verduras.|Mezcla masa con migajas de cerdo cocidas. Forma discos gruesos, cuece en comal y abre para añadir salsa y cebolla.|El relleno de migajas tenía una textura muy particular.
tikin-xic|Tikin xic|Quintana Roo;Yucatán|Pescado,Con carne,Picante|El tikin xic pertenece a la cocina maya de la península de Yucatán. El pescado se marina con achiote y se cocina envuelto en hoja de plátano o sobre brasas.|Mezcla achiote con naranja agria y ajo. Marina el pescado, envuélvelo en hoja de plátano y hornea hasta que esté cocido.|La hoja de plátano aportó un aroma delicado.
enchiladas-potosinas|Enchiladas potosinas|San Luis Potosí|Maíz,Vegetariano,Picante|Las enchiladas potosinas se distinguen por la masa teñida con chile y el relleno de queso. Se sirven dobladas y doradas.|Mezcla masa con chile rojo hidratado y molido. Rellena tortillas pequeñas con queso, dóblalas y dóralas en comal o sartén.|El color de la masa y el queso hacen una combinación preciosa.
aguachile|Aguachile de camarón|Sinaloa|Mariscos,Picante,Con carne|El aguachile sinaloense combina camarón, limón y chile con pepino y cebolla morada. El nivel de picor cambia según la preparación.|Cuece el camarón hasta que esté opaco y firme; enfríalo. Mezcla limón, chile y cilantro, y sirve con pepino y cebolla morada.|El pepino fresco equilibró el chile de la salsa.
carne-asada-sonora|Carne asada estilo Sonora|Sonora|Con carne,Res,Tradicional|En Sonora la carne asada suele reunirse con tortillas de harina, cebollitas y salsas. Es una comida de encuentro familiar y de amigos.|Asa cortes de res sazonados hasta alcanzar una cocción segura. Calienta tortillas de harina y sirve con cebollitas y salsa.|Las tortillas de harina recién calentadas fueron el mejor acompañamiento.
pejelagarto-asado|Pejelagarto asado|Tabasco|Pescado,Con carne,Tradicional|El pejelagarto es un pescado emblemático de Tabasco. Se suele asar y acompañar con tortillas y salsa de chile amashito. Conviene elegir pescado de origen legal.|Limpia el pescado de procedencia autorizada, sazona con sal y asa hasta que esté completamente cocido. Sirve con tortillas y salsa.|El sabor del pescado asado se disfruta mucho con tortilla.
carne-tampiquena|Carne a la tampiqueña|Tamaulipas|Con carne,Res,Picante|La carne a la tampiqueña se vincula con Tampico y suele servirse con frijoles, guacamole y una enchilada. Las guarniciones varían.|Asa un filete de res sazonado hasta una cocción segura. Acompaña con frijoles, guacamole y una enchilada de tortilla con salsa.|Los acompañamientos hicieron muy completo el plato.
mueganos-huamantla|Muéganos de Huamantla|Tlaxcala|Dulce,Postre,Vegetariano|Los muéganos de Huamantla son dulces de pequeñas piezas crujientes unidas con miel de piloncillo. Se encuentran en celebraciones y dulcerías de la región.|Prepara pequeños cuadritos de masa y fríelos hasta dorar. Baña con jarabe de piloncillo y canela y deja enfriar en porciones.|El piloncillo dejó un sabor profundo y cálido.
arroz-tumbada|Arroz a la tumbada|Veracruz|Mariscos,Pescado,Con carne|En la costa veracruzana, el arroz a la tumbada se cocina con caldo de mariscos y se sirve caldoso. La mezcla de especies depende de la pesca disponible.|Sofríe arroz con tomate, ajo y cebolla. Añade caldo de pescado y mariscos limpios; cocina hasta que el arroz y los mariscos estén bien cocidos.|El caldo de tomate le dio al arroz mucho sabor.
asado-boda|Asado de boda|Zacatecas|Con carne,Puerco,Picante|El asado de boda zacatecano se prepara para celebraciones. El cerdo se cocina en una salsa de chiles secos y especias.|Dora el cerdo y añade salsa de chile ancho hidratado con ajo y especias. Cocina lentamente hasta que esté bien cocido y tierno.|La salsa de chile ancho quedó espesa y aromática.
tacos-pastor|Tacos al pastor|Ciudad de México;Puebla|Con carne,Puerco,Picante|Los tacos al pastor se asocian con las taquerías del centro de México. La carne adobada y asada en trompo tiene vínculos con técnicas de cocina de inmigrantes del Mediterráneo oriental.|Adoba láminas de cerdo con achiote, chile y ajo. Cocínalas completamente en sartén y sirve en tortillas con cebolla, cilantro y piña.|La piña fresca equilibró el adobo en cada taco.
tamales|Tamales|Oaxaca;Chiapas;Puebla;Michoacán;Ciudad de México;Yucatán|Maíz,Tradicional|Los tamales son una familia de preparaciones de masa con raíces mesoamericanas. En distintas regiones se envuelven en hojas de maíz o de plátano y llevan rellenos muy variados.|Bate masa de maíz con caldo y grasa al gusto. Rellena hojas hidratadas, envuelve y cuece al vapor hasta que la masa esté firme y cocida.|Las hojas de plátano me recordaron los tamales de mi familia.
""".strip()
DRINK = """
horchata|Agua de horchata de arroz|Ciudad de México;Puebla;Jalisco|Sin alcohol,Fría,Dulce,Vegano|El agua de horchata de arroz se sirve fría en muchas fondas mexicanas. La canela aporta su aroma característico y las recetas familiares varían.|Remoja arroz con canela en agua potable. Licúa, cuela y mezcla con agua fría y azúcar al gusto. Refrigera antes de servir.|La canela se notaba sin resultar demasiado dulce.
pozol-cacao|Pozol de cacao|Chiapas;Tabasco|Sin alcohol,Fría,Cacao,Vegano|El pozol es una bebida de masa de maíz presente en el sureste. Algunas versiones incorporan cacao y se sirven en jícaras.|Mezcla masa de maíz nixtamalizado cocida con cacao molido y agua potable fría. Bate bien y sirve al momento.|Me gustó la textura del maíz con el cacao.
tejuino|Tejuino|Jalisco;Nayarit|Sin alcohol,Fría,Tradicional|El tejuino de maíz se asocia especialmente con Jalisco. Su fermentación tradicional puede producir algo de alcohol, por lo que conviene consultar la preparación.|Mezcla una base de tejuino preparada siguiendo las indicaciones del productor con agua fría y limón. Sirve con hielo y, si quieres, nieve de limón.|El limón le dio un final fresco a la bebida.
bacanora|Bacanora|Sonora|Con alcohol,Agave,Tradicional|El bacanora es un destilado de agave ligado a Sonora. Su elaboración refleja conocimientos locales sobre la cocción y destilación del agave.|Para una degustación de adultos, sirve una pequeña medida de bacanora comercial en una copa limpia. Acompaña con agua y una rodaja de naranja.|Un sorbo pequeño permitió apreciar sus notas de agave.
tequila|Tequila|Jalisco|Con alcohol,Agave,Tradicional|El tequila está ligado a la región jalisciense y se elabora con agave azul bajo una denominación de origen. Sus aromas varían con la maduración.|Para adultos, sirve una pequeña medida de tequila de procedencia autorizada en una copa limpia. Deja reposar un momento y acompaña con agua.|En copa pequeña pude distinguir el aroma del agave.
mezcal|Mezcal|Oaxaca;Guerrero;Durango;Puebla;San Luis Potosí|Con alcohol,Agave,Tradicional|El mezcal reúne tradiciones de destilación de agave en varias regiones mexicanas. Oaxaca es una de ellas y cada comunidad conserva técnicas propias.|Para adultos, sirve una pequeña medida de mezcal etiquetado en una copita. Observa su aroma y acompaña con agua; la naranja es opcional.|Me gustó comparar los aromas antes de probarlo.
sotol|Sotol|Chihuahua;Coahuila;Durango|Con alcohol,Tradicional|El sotol es un destilado del norte de México elaborado a partir de plantas del género Dasylirion. Sus estilos varían según la región y el productor.|Para adultos, sirve una pequeña medida de sotol comercial de origen autorizado. Acompaña con agua y disfruta su aroma lentamente.|Sus notas herbales fueron muy distintas a las del agave.
pulque|Pulque|Hidalgo;Tlaxcala;Puebla;Estado de México|Con alcohol,Tradicional|El pulque es una bebida fermentada de aguamiel de maguey con una larga tradición en el centro de México. Puede servirse natural o como curado.|Sirve pulque fresco de un productor confiable en un vaso limpio. Para un curado, mezcla al momento con fruta preparada y mantén refrigerado.|La versión natural tenía una textura que no esperaba.
cafe-olla|Café de olla|Veracruz;Puebla;Chiapas|Sin alcohol,Caliente,Dulce|El café de olla se prepara con café, canela y piloncillo en hogares de distintas regiones. Veracruz y Chiapas son también zonas cafetaleras reconocidas.|Calienta agua con canela y piloncillo. Añade café molido, deja infusionar unos minutos y cuela antes de servir.|El aroma de la canela llenó la cocina.
agua-chaya|Agua de chaya con piña|Yucatán;Campeche|Sin alcohol,Fría,Dulce,Vegano|La chaya forma parte de la cocina de la península de Yucatán. En aguas frescas se combina con frutas como la piña y se sirve fría.|Cuece bien las hojas de chaya antes de usarlas y desecha el agua de cocción. Licúa con piña y agua potable, endulza al gusto y enfría.|La piña hizo que la bebida resultara muy refrescante.
""".strip()

def records(text, kind):
    result = []
    for line in text.splitlines():
        ident, title, states, tags, details, preparation, comment = line.split("|")
        regions = states.split(";")
        locations = [{"region": state, "latitude": STATES[state][1], "longitude": STATES[state][2]} for state in regions]
        first = regions[0]
        samples = [
            {"author": "Lucía del Camino", "location": STATES[first][0] + ", " + first, "message": comment},
            {"author": "Mateo Sazón", "location": STATES[regions[-1]][0] + ", " + regions[-1],
             "message": "Me gustó conocer esta preparación y descubrir cómo cambia de una familia a otra."}
        ]
        if ident == "tacos-pastor":
            samples = [
                {"author": "Lucía del Camino", "location": "Tlalpan, Ciudad de México", "message": comment},
                {"author": "Mateo Sazón", "location": "Coyoacán, Ciudad de México", "message": "Me gustó pedir la salsa aparte y ajustar el picante."},
                {"author": "Ana del Norte", "location": "Monterrey, Nuevo León", "message": "Los probé en Monterrey y disfruté el toque de cilantro."},
                {"author": "Diego Comal", "location": "Iztapalapa, Ciudad de México", "message": "La tortilla recién caliente hizo toda la diferencia."}
            ]
        result.append(dict(id=ident, kind=kind, title=title, regions=locations, tags=tags.split(","),
                           details=details, preparation=preparation, sampleComments=samples,
                           imageName=None, photoCredit=None))
    return result

FOOD += "\n" + """
mole-poblano|Mole poblano|Puebla;Oaxaca|Picante,Con carne,Pollo,Tradicional|El mole poblano combina chiles secos, semillas y especias. En Puebla se sirve con frecuencia en celebraciones. Las recetas cambian entre cocinas familiares.|Tuesta e hidrata chiles secos. Licúa con semillas, especias y caldo; cocina la salsa lentamente y sirve sobre pollo bien cocido.|La salsa tenía un aroma profundo a chile y especias.
cochinita-pibil|Cochinita pibil|Yucatán;Quintana Roo;Campeche|Con carne,Puerco,Tradicional|La cochinita pibil se relaciona con la cocina maya de la península de Yucatán. El achiote y la naranja agria dan sabor al cerdo cocinado lentamente en hoja de plátano.|Marina cerdo con achiote y naranja agria. Envuelve en hoja de plátano y hornea hasta que esté completamente cocido. Sirve con cebolla morada.|La cebolla morada acompañó muy bien la carne.
nopales-frijol|Ensalada de nopales con frijol|Ciudad de México;Estado de México;Hidalgo|Vegano,Vegetariano,Sin chile,Tradicional|Los nopales cocidos y el frijol forman parte de muchas mesas del altiplano. Esta ensalada vegetal es una manera sencilla de combinarlos.|Cuece nopales picados y escúrrelos. Mezcla con frijoles cocidos, jitomate, cebolla, cilantro y limón.|El limón y el cilantro dieron frescura a los nopales.
""".strip()
DRINK += "\n" + """
agua-jamaica|Agua de jamaica|Veracruz;Ciudad de México;Puebla|Sin alcohol,Agua fresca,Fría,Dulce,Vegano|La infusión de flor de jamaica se sirve como agua fresca en muchas mesas mexicanas. Su sabor ácido permite ajustar el dulzor al gusto.|Hierve flores de jamaica secas en agua potable. Cuela, diluye con agua fría y endulza al gusto.|Me gustó el equilibrio entre la acidez y el dulzor.
chocolate-agua|Chocolate de agua|Oaxaca;Chiapas;Tabasco|Sin alcohol,Caliente,Cacao,Tradicional|En Oaxaca el chocolate de agua se bate para formar espuma. El cacao y la canela acompañan desayunos y reuniones familiares.|Disuelve chocolate de mesa en agua caliente. Bate con un molinillo hasta formar espuma y sirve enseguida.|La espuma hizo especial el primer sorbo.
""".strip()
catalog = records(FOOD, "recipe") + records(DRINK, "drink")
target = ROOT / "backend" / "regional_catalog.json"
# Keep independently reviewed photo credits when rebuilding the editorial text.
previous = {e["id"]: e for e in json.loads(target.read_text())} if target.exists() else {}
# Keep separately researched entries and their references when rebuilding.
generated_ids = {entry["id"] for entry in catalog}
catalog.extend(entry for key, entry in previous.items() if key not in generated_ids and entry.get("sources"))
for entry in catalog:
    old = previous.get(entry["id"], {})
    for key in ("imageName", "photoCredit", "samplePhoto", "sources"):
        if old.get(key): entry[key] = old[key]
catalog.sort(key=lambda e: e["id"] != "mole-poblano")
target.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n")
asset = ROOT / "MexicoEnLaPielApp/Assets.xcassets/RegionalCatalog.dataset"
asset.mkdir(exist_ok=True)
(asset / "regional_catalog.json").write_bytes(target.read_bytes())
(asset / "Contents.json").write_text(json.dumps({"data": [{"filename": "regional_catalog.json", "idiom": "universal"}],
    "info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
print(f"Built {len(catalog)} entries")
