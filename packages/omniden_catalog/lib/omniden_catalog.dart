/// Omni Den's board catalogue: every board described once, in `boards/`,
/// read and checked here, with what each board and pin can do and the
/// firmware's generated pin table.
library;

export 'src/conformance.dart' show boardFileKeys, conformanceProblems;
export 'src/catalog.dart' show Catalog, Support, boardSources, builtInCatalog;
export 'src/firmware_header.dart'
    show
        FirmwareCap,
        FirmwareTable,
        firmwareCaps,
        firmwareHeader,
        firmwareBuilds,
        firmwarePinText,
        firmwareReadme,
        readmeSections,
        withFirmwareReadme,
        gpioList,
        firmwareTables;
export 'src/model.dart';
export 'src/parse.dart'
    show CatalogException, boardFileSuffix, boardFormat, gpioOfRef;
export 'src/vocab.dart';
