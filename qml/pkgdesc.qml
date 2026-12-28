import QtQuick 2.12

Item {
    property string pkgName: "SendWay X3"
    property string pkgDescriptionMd: "README_PKG.md"
    property string pkgLisp: "sendway_x3.lisp"
    property string pkgQml: "SendWayX3.qml"
    property bool pkgQmlIsFullscreen: false
    property string pkgOutput: "../SendWayX3.vescpkg"

    function isCompatible(fwRxParams) {
        return fwRxParams.hwTypeStr().toLowerCase() == "vesc";
    }
}
