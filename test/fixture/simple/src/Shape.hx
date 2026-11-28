/** Something that has an area. */
interface Shape {

    /** The area, in square units. */
    function area():Float;

}

/** A circle, told by its radius. */
class Circle implements Shape {

    public final radius:Float;

    public function new(radius:Float) {
        this.radius = radius;
    }

    public function area():Float {
        return Math.PI * radius * radius;
    }

    /** The same circle, `factor` times as wide. */
    public function scaled(factor:Float):Circle {
        return new Circle(radius * factor);
    }

}
